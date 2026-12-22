// Common utilities shared between Elements.res and PaymentSession.res updateIntent flows.
// This file extracts the shared logic so both flows stay DRY.

open Utils
open Identity
open EventListenerManager
open HyperLoggerTypes

// --- Iframe messaging helpers ---

let postMessageToIframes = (iframes: array<Nullable.t<Dom.element>>, message) => {
  let sdkOrigin = URLModule.makeUrl(ApiEndpoint.sdkDomainUrl).origin
  iframes->Array.forEach(ifR => {
    if ifR->Nullable.toOption->Option.mapOr(false, Window.Element.isConnected) {
      ifR->Window.iframePostMessage(message, ~targetOrigin=sdkOrigin)
    }
  })
}

let connectedFrames = iframes =>
  iframes->Array.filter(frame =>
    frame->Nullable.toOption->Option.mapOr(false, Window.Element.isConnected)
  )

let paymentFrames = iframes =>
  iframes->Array.filter(frame =>
    frame->Nullable.toOption->Option.flatMap(frame => WidgetRegistry.frames->WeakMap.get(frame))
    ->Option.mapOr(false, state => state.componentType === "payment")
  )

let postResponseToIframes = (iframes, key, response) => {
  postMessageToIframes(iframes, [(key, response)]->Dict.fromArray)
}

let setOverlayLoading = (iframes, isLoading) => {
  postResponseToIframes(iframes, "updateIntentLoading", isLoading->JSON.Encode.bool)
}

// --- Ready signal listener ---

let waitForReady = iframes => {
  let sdkOrigin = URLModule.makeUrl(ApiEndpoint.sdkDomainUrl).origin
  Promise.make((resolve, _) => {
    let activity = `updateIntent.ready-${generateRandomString(16)}`
    let pending = ref(iframes->connectedFrames)
    let observer = ref(None)
    let settled = ref(false)
    let finishIfReady = () => {
      pending := pending.contents->connectedFrames
      if !settled.contents && pending.contents->Array.length === 0 {
        settled := true
        removeSmartEventListener("message", activity)
        observer.contents->Option.forEach(Window.disconnectMutations)
        resolve()
      }
    }
    let onMessage = (event: Types.event) => {
      let dict = event.data->anyTypeToJson->getDictFromJson
      if dict->getBool("ready", false) {
        pending := pending.contents->Array.filter(iframe =>
          !(iframe->Nullable.toOption->Option.mapOr(false, element =>
            PaymentMessageSecurity.isExpectedSender(
                ~source=element->Window.contentWindow,
                ~origin=sdkOrigin,
                ~eventSource=event.source,
                ~eventOrigin=event.origin,
            )
          ))
        )
        finishIfReady()
      }
    }
    addSmartEventListener("message", onMessage, activity)
    // A merchant may remove a participant while its refreshed screen loads,
    // including from that widget's ready callback. Removed frames cannot block completion.
    let removalObserver = Window.makeMutationObserver(finishIfReady)
    observer := Some(removalObserver)
    Window.querySelector("body")->Nullable.toOption->Option.forEach(body =>
      removalObserver->Window.observeMutations(body, {childList: true, subtree: true})
    )
    finishIfReady()
  })
}

// --- Credential parsing ---

let getNewCredentials = async (~callback: unit => promise<JSON.t>, ~currentClientSecret) => {
  let callbackResult = await callback()
  let newSdkAuthorization = callbackResult->getDictFromJson->getString("sdkAuthorization", "")
  // Note: under the new SDK auth contract, client_secret is no longer embedded in the token.
  // We unconditionally return currentClientSecret so that callers continue using the original secret.
  (newSdkAuthorization, currentClientSecret)
}

// --- Send credentials update to iframes ---

let sendElementsUpdateToIframes = (iframes, ~newSdkAuthorization, ~newClientSecret) => {
  postMessageToIframes(
    iframes,
    [
      ("ElementsUpdate", true->JSON.Encode.bool),
      ("sdkAuthorization", newSdkAuthorization->JSON.Encode.string),
      ("clientSecret", newClientSecret->JSON.Encode.string),
      ("options", Dict.make()->JSON.Encode.object),
    ]->Dict.fromArray,
  )
}

// --- Shared error response helpers ---

// Error response when updateIntent is already in progress (used as early return guard).
let updateIntentInProgressResponse = () =>
  getFailedSubmitResponse(
    ~message="An updateIntent operation is already in progress.",
    ~errorType="update_intent_error",
  )

// Error response when confirm is blocked because updateIntent is in progress.
// Uses getFailedSubmitResponse (same format as Elements/Hyper).
let confirmBlockedResponse = () =>
  getFailedSubmitResponse(
    ~message="Cannot confirm payment while updateIntent is in progress.",
    ~errorType="update_intent_error",
  )

// Same as confirmBlockedResponse but uses handleFailureResponse (used in PaymentSessionMethods).
let confirmBlockedResponseForSession = () =>
  handleFailureResponse(
    ~message="Cannot confirm payment while updateIntent is in progress.",
    ~errorType="update_intent_error",
  )

// --- Forward a data promise to iframes ---

// Checks if an API response JSON indicates an error.
// Returns true for null responses or responses containing an "error" key.
let isErrorResponse = (json: JSON.t) => {
  switch json->JSON.Classify.classify {
  | Null => true
  | Object(dict) => dict->Dict.get("error")->Option.isSome
  | _ => false
  }
}

// When a data promise resolves, posts the result to all iframes under the given key.
let forwardPromiseToIframes = (iframes, promise, key) => {
  promise->Promise.then(json => {
    postResponseToIframes(iframes, key, json)
    Promise.resolve(json)
  })
}

// --- PreMountLoader iframe management ---

let mountPreMountLoaderFrame = (~selectorString, ~queryParams, ~title=?) => {
  let url = URLModule.makeUrl(`${ApiEndpoint.sdkDomainUrl}/index.html`)
  queryParams->Array.forEach(((key, value)) => url.searchParams.set(key, value))
  url.searchParams.set("parentOrigin", Window.Location.origin)

  let wrapper = Window.createElement("div")
  wrapper->Window.setAttribute("id", `orca-element-${selectorString}`)
  wrapper->Window.setAttribute("style", "height: 0px; width: 0px; display: none;")
  wrapper->Window.setAttribute("class", "preMountLoader")

  let fullscreenSlot = Window.createElement("div")
  fullscreenSlot->Window.setAttribute("id", `orca-fullscreen-iframeRef-${selectorString}`)
  wrapper->Window.appendChildElement(fullscreenSlot)

  let iframe = Window.createElement("iframe")
  let iframeId = `orca-payment-element-iframeRef-${selectorString}`
  iframe->Window.setAttribute("id", iframeId)
  iframe->Window.setAttribute("name", iframeId)
  title->Option.forEach(value => iframe->Window.setAttribute("title", value))
  iframe->Window.setAttribute("src", url.href)
  iframe->Window.setAttribute("allow", "*")
  iframe->Window.setAttribute("style", "outline: none;")
  wrapper->Window.appendChildElement(iframe)

  let container = Window.createElement("div")
  container->Window.appendChildElement(wrapper)
  Window.body->Window.appendChild(container)
  iframe->Nullable.make
}

// Mounts a hidden preMountLoader iframe that makes API calls, returns the iframe element.
// Removes any existing preMountLoader with the same selectorString before creating a new one.
let mountPreMountLoaderIframe = (
  ~publishableKey,
  ~sdkSessionId,
  ~endpoint,
  ~customPodUri,
  ~isTestMode,
  ~isSdkParamsEnabled,
  ~selectorString,
  ~currentClientSecret,
  ~currentSdkAuthorization,
) => {
  // Remove any existing preMountLoader iframe + its wrapper div before creating a new one
  let existingIframe = Window.querySelector(`#orca-payment-element-iframeRef-${selectorString}`)
  switch existingIframe->Nullable.toOption {
  | Some(iframe) => {
      let wrapperDiv = Window.querySelector(`#orca-element-${selectorString}`)
      switch wrapperDiv->Nullable.toOption {
      | Some(wrapper) => wrapper->remove
      | None => iframe->remove
      }
    }
  | None => ()
  }

  let componentType = "preMountLoader"
  let merchantHostname = Window.Location.hostname
  let isTestModeValue = isTestMode->getStringFromBool
  let isSdkParamsEnabledValue = isSdkParamsEnabled->getStringFromBool
  mountPreMountLoaderFrame(
    ~selectorString,
    ~title="Orca Payment Element Frame",
    ~queryParams=[
      ("fullscreenType", componentType),
      ("publishableKey", publishableKey),
      ("clientSecret", currentClientSecret),
      ("sessionId", sdkSessionId),
      ("endpoint", endpoint),
      ("merchantHostname", merchantHostname),
      ("customPodUri", customPodUri),
      ("isTestMode", isTestModeValue),
      ("isSdkParamsEnabled", isSdkParamsEnabledValue),
      ("sdkAuthorization", currentSdkAuthorization),
    ],
  )
}

// Removes the preMountLoader iframe and its wrapper div from the DOM.
let unMountPreMountLoaderIframe = (selectorString: string) => {
  [
    "onPreMountLoaderIframeCallback",
    "onSessionTokensData-shared",
    "onSdkConfigsData-shared",
    "onClientListData-shared",
  ]->Array.forEach(name => removeSmartEventListener("message", `${name}-${selectorString}`))
  let wrapperDiv = Window.querySelector(`#orca-element-${selectorString}`)
  switch wrapperDiv->Nullable.toOption {
  | Some(wrapper) => wrapper->remove
  | None => ()
  }
}

// Sets up the preMountLoader iframe and creates promises for all API responses.
// Returns a tuple of (sessionTokensData, sdkConfigsData, clientListData).
// clientListData is the single source for both payment_methods and
// customer_payment_methods data (replaces the old paymentMethodsData/
// customerPaymentMethodsData pair).
// Can be called during init and during updateIntent.
let setupPreMountLoaderPromises = (
  ~publishableKey,
  ~sdkSessionId,
  ~endpoint,
  ~customPodUri,
  ~isTestMode,
  ~isSdkParamsEnabled,
  ~selectorString,
  ~currentClientSecret,
  ~currentSdkAuthorization,
  ~logger: HyperLoggerTypes.loggerMake,
) => {
  let preMountLoaderIframeDiv = mountPreMountLoaderIframe(
    ~publishableKey,
    ~sdkSessionId,
    ~endpoint,
    ~customPodUri,
    ~isTestMode,
    ~isSdkParamsEnabled,
    ~selectorString,
    ~currentClientSecret,
    ~currentSdkAuthorization,
  )

  let sdkOrigin = URLModule.makeUrl(ApiEndpoint.sdkDomainUrl).origin
  let isFromPreMountLoader = (event: Types.event) =>
    preMountLoaderIframeDiv
    ->Nullable.toOption
    ->Option.map(iframe =>
      PaymentMessageSecurity.isExpectedSender(
        ~source=iframe->Window.contentWindow,
        ~origin=sdkOrigin,
        ~eventSource=event.source,
        ~eventOrigin=event.origin,
      )
    )
    ->Option.getOr(false)

  let preMountLoaderMountedPromise = Promise.make((resolve, _reject) => {
    let preMountLoaderIframeCallback = (ev: Types.event) => {
      let json = ev.data->anyTypeToJson
      let dict = json->getDictFromJson
      if (
        isFromPreMountLoader(ev) &&
        dict->Dict.get("preMountLoaderIframeMountedCallback")->Option.isSome
      ) {
        resolve(true->JSON.Encode.bool)
      } else if (
        isFromPreMountLoader(ev) && dict->Dict.get("preMountLoaderIframeUnMount")->Option.isSome
      ) {
        unMountPreMountLoaderIframe(selectorString)
        logger.setLogInfo(~value="", ~eventName=PRE_MOUNT_LOADER_CLEANUP)
      }
    }
    addSmartEventListener(
      "message",
      preMountLoaderIframeCallback,
      `onPreMountLoaderIframeCallback-${selectorString}`,
    )
  })

  // Creates a promise that resolves when the preMountLoader sends back data for a given key.
  // Waits for the iframe to mount first, then posts a request and listens for the response.
  let createDataPromise = (~dataKey, ~listenerName, ~sendKey) => {
    let listenerName = `${listenerName}-${selectorString}`
    preMountLoaderMountedPromise->Promise.then(_ => {
      Promise.make((resolve, _) => {
        let handleData = (event: Types.event) => {
          let json = event.data->anyTypeToJson
          let dict = json->getDictFromJson
          if isFromPreMountLoader(event) && dict->getString("data", "") === dataKey {
            removeSmartEventListener("message", listenerName)
            resolve(dict->getJsonFromDict("response", JSON.Encode.null))
          }
        }
        addSmartEventListener("message", handleData, listenerName)
        let msg = [(sendKey, true->JSON.Encode.bool)]->Dict.fromArray
        preMountLoaderIframeDiv->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
      })
    })
  }

  let sessionTokensData = createDataPromise(
    ~dataKey="session_tokens",
    ~listenerName="onSessionTokensData-shared",
    ~sendKey="sendSessionTokensResponse",
  )

  let sdkConfigsData = createDataPromise(
    ~dataKey="sdk_configs",
    ~listenerName="onSdkConfigsData-shared",
    ~sendKey="sendSdkConfigsResponse",
  )

  let clientListData = createDataPromise(
    ~dataKey="client_list",
    ~listenerName="onClientListData-shared",
    ~sendKey="sendClientListResponse",
  )

  let requestMsg =
    [("requestPreMountLoaderMountedCallback", true->JSON.Encode.bool)]->Dict.fromArray
  preMountLoaderIframeDiv->Window.iframePostMessage(requestMsg, ~targetOrigin=sdkOrigin)

  Promise.all([sessionTokensData, sdkConfigsData, clientListData])
  ->Promise.then(_ => {
    let msg = [("cleanUpPreMountLoaderIframe", true->JSON.Encode.bool)]->Dict.fromArray
    preMountLoaderIframeDiv->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
    Promise.resolve()
  })
  ->Promise.catch(_ => Promise.resolve())
  ->ignore

  (sessionTokensData, sdkConfigsData, clientListData)
}

// --- Core performUpdateIntent ---

// The core updateIntent implementation. Both Elements and PaymentSession call this.
// Returns JSON.t directly — success JSON on success, error JSON on failure.
// Handles concurrency guard internally.
// If any API call fails, refs are NOT updated (old data preserved) and error is returned.
let performUpdateIntent = async (
  ~isUpdateIntentInProgress: ref<bool>,
  ~clientSecretRef: ref<string>,
  ~sdkAuthorizationRef: ref<string>,
  ~sessionTokensDataPromise: ref<promise<JSON.t>>,
  ~sdkConfigsDataPromise: ref<promise<JSON.t>>,
  ~clientListDataPromise: ref<promise<JSON.t>>,
  ~getIframes: unit => array<Nullable.t<Dom.element>>,
  ~callback: unit => promise<JSON.t>,
  ~publishableKey,
  ~sdkSessionId,
  ~endpoint,
  ~customPodUri,
  ~isTestMode,
  ~isSdkParamsEnabled,
  ~selectorString,
  ~shouldWaitForReady,
  ~logger: HyperLoggerTypes.loggerMake,
  ~onPaymentContextChange: unit => unit=() => (),
) => {
  if isUpdateIntentInProgress.contents {
    updateIntentInProgressResponse()
  } else {
    isUpdateIntentInProgress.contents = true

    logger.setLogInfo(~value="Update Intent Initiated", ~eventName=UPDATE_INTENT)

    let response = try {
      // Get new credentials from merchant callback
      let callbackResult = await callback()
      let newSdkAuthorization = callbackResult->getDictFromJson->getString("sdkAuthorization", "")

      // Mount new preMountLoader with new credentials (refs NOT updated yet —
      // we validate all API responses before committing any state changes).
      let (
        newSessionTokensPromise,
        newSdkConfigsDataPromise,
        newClientListDataPromise,
      ) = setupPreMountLoaderPromises(
        ~publishableKey,
        ~sdkSessionId,
        ~endpoint,
        ~customPodUri,
        ~isTestMode,
        ~isSdkParamsEnabled,
        ~selectorString,
        ~currentClientSecret=clientSecretRef.contents,
        ~currentSdkAuthorization=newSdkAuthorization,
        ~logger,
      )

      // Wait for ALL API responses before updating anything.
      let results = await Promise.all([
        newSessionTokensPromise,
        newSdkConfigsDataPromise,
        newClientListDataPromise,
      ])

      // Check if any API response indicates an error
      let firstError = results->Array.find(isErrorResponse)

      switch firstError {
      | Some(errorJson) =>
        // API call failed — don't update refs, clean up new preMountLoader, return error
        unMountPreMountLoaderIframe(selectorString)
        let errorMessage =
          errorJson
          ->getDictFromJson
          ->getDictFromDict("error")
          ->getString("message", "An API call failed during updateIntent.")
        logger.setLogError(~value=errorMessage, ~eventName=UPDATE_INTENT)
        getFailedSubmitResponse(~message=errorMessage, ~errorType="update_intent_error")

      | None =>
        // All API calls succeeded — now commit state changes

        sdkAuthorizationRef.contents = newSdkAuthorization
        logger.setSdkAuthorization(newSdkAuthorization)

        sessionTokensDataPromise.contents = newSessionTokensPromise
        sdkConfigsDataPromise.contents = newSdkConfigsDataPromise
        clientListDataPromise.contents = newClientListDataPromise
        onPaymentContextChange()

        // Mounts and removals can occur during the merchant callback or API
        // requests. Resolve targets only after refreshed state is committed.
        let iframes = getIframes()->connectedFrames
        let readyFrames = iframes->paymentFrames

        if shouldWaitForReady {
          // Newly mounted frames did not receive the initial overlay message.
          // Arm their refreshed-list readiness before sending credentials/data.
          setOverlayLoading(readyFrames, true)
        }

        // Send ElementsUpdate to all inner iframes with new credentials
        logger.setLogInfo(~value="Update SDK Sent to Iframes", ~eventName=UPDATE_SDK)
        sendElementsUpdateToIframes(
          iframes,
          ~newSdkAuthorization,
          ~newClientSecret=clientSecretRef.contents,
        )

        // Wait for the payment element to signal ready (only if a payment element is mounted)
        let readyPromise = if shouldWaitForReady && readyFrames->Array.length > 0 {
          Some(waitForReady(readyFrames))
        } else {
          None
        }

        // Forward fresh data to all mounted iframes. clientList is the single
        // source for both payment_methods and customer_payment_methods data,
        // forwarded once under the "clientList" key (retired the separate
        // "paymentMethodList"/"customerPaymentMethods" keys).
        let _ = await Promise.all([
          forwardPromiseToIframes(iframes, newSessionTokensPromise, "sessions"),
          forwardPromiseToIframes(iframes, newSdkConfigsDataPromise, "sdkConfigs"),
          forwardPromiseToIframes(iframes, newClientListDataPromise, "clientList"),
        ])

        switch readyPromise {
        | Some(p) => await p
        | None => ()
        }

        logger.setLogInfo(~value="Update Intent Completed Successfully", ~eventName=UPDATE_INTENT)
        [("status", "succeeded"->JSON.Encode.string)]->getJsonFromArrayOfJson
      }
    } catch {
    | Exn.Error(e) =>
      let msg = Exn.message(e)->Option.getOr("Something went wrong during updateIntent!")
      logger.setLogError(~value=msg, ~eventName=UPDATE_INTENT)
      getFailedSubmitResponse(~message=msg, ~errorType="update_intent_error")
    | _ =>
      let msg = "An unexpected error occurred during updateIntent."
      logger.setLogError(~value=msg, ~eventName=UPDATE_INTENT)
      getFailedSubmitResponse(~message=msg, ~errorType="update_intent_error")
    }
    isUpdateIntentInProgress.contents = false
    response
  }
}
