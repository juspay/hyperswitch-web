open Types
open ErrorUtils
open Identity
open Utils
open EventListenerManager

type trustPayFunctions = {
  finishApplePaymentV2: (string, ApplePayTypes.paymentRequestData, string) => promise<JSON.t>,
  executeGooglePayment: (string, GooglePayType.paymentDataRequest) => promise<JSON.t>,
}
@new external trustPayApi: JSON.t => trustPayFunctions = "TrustPayApi"

let make = (
  options,
  setIframeRef,
  ~sdkSessionId,
  ~publishableKey,
  ~logger: option<HyperLoggerTypes.loggerMake>,
  ~analyticsMetadata,
  ~customBackendUrl,
  ~redirectionFlags: JotaiAtomTypes.redirectionFlags,
  ~isTestMode=false,
  ~preloadSDKWithParams=Dict.make(),
  ~isUpdateIntentInProgress: ref<bool>,
  ~clientSecretRef: ref<string>,
  ~sdkAuthorizationRef: ref<string>,
  ~sessionTokensDataPromise: ref<promise<JSON.t>>,
  ~sdkConfigsDataPromise: ref<promise<JSON.t>>,
  ~clientListDataPromise: ref<promise<JSON.t>>,
  ~confirmPayment: JSON.t => promise<JSON.t>,
  ~onSubmitResponse: (Nullable.t<Dom.element>, JSON.t) => unit,
  ~isTrustedPaymentMessage: Types.event => bool,
  ~isTrustedRedirectMessage: Types.event => bool,
  ~onFullscreenCreated: (Dom.element, JSON.t) => unit,
  ~paymentContextFrames: option<ref<array<Nullable.t<Dom.element>>>>=?,
  ~onPaymentContextChange: unit => unit=() => (),
) => {
  try {
    let iframeRef = []
    let elementsInstanceId = generateRandomString(16)
    let logger = logger->Option.getOr(LoggerUtils.defaultLoggerConfig)
    let savedPaymentElement = Dict.make()
    let makeEventListenerTracker = LoggerUtils.makeEventListenerTrackerFactory(~logger)
    let localOptions = options->JSON.Decode.object->Option.getOr(Dict.make())
    let logAppearance = AppearanceLogger.make(~logger)
    localOptions->logAppearance(~trigger="create")

    let endpoint = ApiEndpoint.getApiEndPoint(~publishableKey)
    let redirect = ref("if_required")

    let appearance =
      localOptions->Dict.get("appearance")->Option.getOr(Dict.make()->JSON.Encode.object)
    let launchTime = localOptions->getFloat("launchTime", 0.0)

    let fonts =
      localOptions
      ->Dict.get("fonts")
      ->Option.flatMap(JSON.Decode.array)
      ->Option.getOr([])
      ->JSON.Encode.array

    let blockConfirm =
      GlobalVars.isInteg &&
      options
      ->JSON.Decode.object
      ->Option.flatMap(x => x->Dict.get("blockConfirm"))
      ->Option.flatMap(JSON.Decode.bool)
      ->Option.getOr(false)
    let customPodUri =
      options
      ->JSON.Decode.object
      ->Option.flatMap(x => x->Dict.get("customPodUri"))
      ->Option.flatMap(JSON.Decode.string)
      ->Option.getOr("")

    logger.setLogInfo(
      ~value=`Initializing Elements SDK - isTestMode: ${isTestMode->getStringFromBool}`,
      ~eventName=TEST_MODE,
    )

    logger.setLogInfo(
      ~value=`Preloading SDK With Params: ${preloadSDKWithParams
        ->PaymentType.sanitizePreloadSdkParms
        ->Identity.anyTypeToJson
        ->JSON.stringify}`,
      ~eventName=PRELOAD_SDK_WITH_PARAMS,
    )

    let localSelectorString = `hyper-preMountLoader-iframe-${elementsInstanceId}`

    let locale = localOptions->getJsonStringFromDict("locale", "auto")
    let loader = localOptions->getJsonStringFromDict("loader", "")

    let hasSdkAuthorization = sdkAuthorizationRef.contents !== ""

    if !isTestMode && !hasSdkAuthorization && clientSecretRef.contents === "" {
      manageErrorWarning(REQUIRED_PARAMETER, ~dynamicStr="clientSecret", ~logger)
    }

    let clientSecretReMatch = RegExp.test(
      ".+_secret_[A-Za-z0-9]+"->RegExp.fromString,
      clientSecretRef.contents,
    )

    let isTaxCalculationEnabled = ref(false)

    let isSdkParamsEnabled = preloadSDKWithParams->Dict.toArray->Array.length > 0

    // --- Initial preMountLoader setup ---
    // TODO(sdk-configs): For consumers who provide profileId at Hyper.init time (before
    // elements() is called), the sdk-configs API call could be prefetched early in Hyper.make()
    // and the result passed in here, avoiding the round-trip through PreMountLoader.
    // Currently deferred to PreMountLoader for consistency with the other 3 pre-mount calls.
    let (
      initialSessionTokensPromise,
      initialSdkConfigsPromise,
      initialClientListPromise,
    ) = UpdateIntentHelpersNew.setupPreMountLoaderPromises(
      ~publishableKey,
      ~sdkSessionId,
      ~endpoint,
      ~customPodUri,
      ~isTestMode,
      ~isSdkParamsEnabled,
      ~selectorString=localSelectorString,
      ~currentClientSecret=clientSecretRef.contents,
      ~currentSdkAuthorization=sdkAuthorizationRef.contents,
      ~logger,
    )

    // Extract isTaxCalculationEnabled from the clientList response
    // (Elements-specific). clientList nests this under intent_data, unlike
    // the old paymentMethods response which had it at the top level.
    initialClientListPromise
    ->Promise.then(json => {
      isTaxCalculationEnabled.contents =
        json
        ->getDictFromJson
        ->getDictFromDict("intent_data")
        ->getBool("is_tax_calculation_enabled", false)
      Promise.resolve(json)
    })
    ->Promise.catch(_ => Promise.resolve(JSON.Encode.null))
    ->ignore

    // Store initial data promises in shared refs so they're accessible during updateIntent
    sessionTokensDataPromise.contents = initialSessionTokensPromise
    sdkConfigsDataPromise.contents = initialSdkConfigsPromise
    clientListDataPromise.contents = initialClientListPromise
    onPaymentContextChange()

    let sdkOrigin = URLModule.makeUrl(ApiEndpoint.sdkDomainUrl).origin
    // A merchant can reuse a container id after unmounting. Correlate top-window
    // wallet replies with the actual iframe, so an old session cannot reach its replacement.
    let walletRoutes = WidgetRegistry.walletRoutes
    let walletRouteId = iframe =>
      iframe
      ->Nullable.toOption
      ->Option.map(element => {
        switch walletRoutes->WeakMap.get(element) {
        | Some(routeId) => routeId
        | None =>
          let routeId = generateRandomString(16)
          walletRoutes->WeakMap.set(element, routeId)->ignore
          routeId
        }
      })
      ->Option.getOr("")
    let addFrameMessageListener = (mountedIframeRef, handler, activity) =>
      mountedIframeRef->Nullable.toOption->Option.forEach(frame =>
        WidgetRegistry.addMessageListener(frame, handler, activity)
      )
    let addWalletMessageListener = (mountedIframeRef, handler, activity, ~allowSelf=false) => {
      let routeId = walletRouteId(mountedIframeRef)
      let listenerId =
        mountedIframeRef
        ->Nullable.toOption
        ->Option.map(element =>
          element->Window.getAttribute("id")->Nullable.toOption->Option.getOr("")
        )
        ->Option.getOr("")
      let handleTrusted = (ev: Types.event) => {
        let fromWidget =
          mountedIframeRef
          ->Nullable.toOption
          ->Option.map(iframe =>
            iframe->Window.Element.isConnected &&
              PaymentMessageSecurity.isExpectedSender(
                ~source=iframe->Window.contentWindow,
                ~origin=sdkOrigin,
                ~eventSource=ev.source,
                ~eventOrigin=ev.origin,
              )
          )
          ->Option.getOr(false)
        let fromSelf =
          allowSelf &&
          routeId !== "" &&
          ev.data->anyTypeToJson->getDictFromJson->getString("walletRoutingId", "") === routeId &&
          mountedIframeRef
          ->Nullable.toOption
          ->Option.map(Window.Element.isConnected)
          ->Option.getOr(false) &&
          ev.origin === Window.selfOrigin &&
          (ev.source === window || ev.source === topParent)
        if fromWidget || fromSelf {
          handler(ev)
        }
      }

      // A delayed session response from a removed widget must not replace a
      // new widget's listener when the merchant reuses the same container id.
      if (
        mountedIframeRef
        ->Nullable.toOption
        ->Option.map(Window.Element.isConnected)
        ->Option.getOr(false)
      ) {
        addFrameMessageListener(mountedIframeRef, handleTrusted, `${activity}-${listenerId}`)
      }
    }

    let onPlaidCallback = mountedIframeRef => {
      (ev: Types.event) => {
        let json = ev.data->anyTypeToJson
        let dict = json->getDictFromJson
        let isPlaidExist = dict->getBool("isPlaid", false)
        if isTrustedPaymentMessage(ev) && isPlaidExist {
          mountedIframeRef->Window.iframePostMessage(
            [("isPlaid", true->JSON.Encode.bool), ("data", json)]->Dict.fromArray,
            ~targetOrigin=sdkOrigin,
          )
        }
      }
    }

    let onPazeCallback = mountedIframeRef => {
      (event: Types.event) => {
        let json = event.data->anyTypeToJson
        let dict = json->getDictFromJson
        if isTrustedPaymentMessage(event) && dict->getBool("isPaze", false) {
          let msg = [("data", json)]->Dict.fromArray
          mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
        }
      }
    }

    let forwardPaymentMethodsToIframe = (mountedIframeRef, ~disableSavedPaymentMethods) => {
      clientListDataPromise.contents->Promise.then(json => {
        let forwardOwnedOverlay = callback =>
          (event: Types.event) => {
            if WidgetRegistry.ownsOverlaySource(event.source, mountedIframeRef) {
              callback(event)
            }
          }
        addFrameMessageListener(
          mountedIframeRef,
          forwardOwnedOverlay(onPlaidCallback(mountedIframeRef)),
          `onPlaidCallback-${walletRouteId(mountedIframeRef)}`,
        )
        addFrameMessageListener(
          mountedIframeRef,
          forwardOwnedOverlay(onPazeCallback(mountedIframeRef)),
          `onPazeCallback-${walletRouteId(mountedIframeRef)}`,
        )

        let isApplePayPresent = PaymentMethodsRecord.getPaymentMethodTypeFromList(
          ~paymentMethodListValue=json
          ->getDictFromJson
          ->PaymentMethodsRecord.itemToObjMapperFromClientList,
          ~paymentMethod="wallet",
          ~paymentMethodType="apple_pay",
        )->Option.isSome

        let isGooglePayPresent = PaymentMethodsRecord.getPaymentMethodTypeFromList(
          ~paymentMethodListValue=json
          ->getDictFromJson
          ->PaymentMethodsRecord.itemToObjMapperFromClientList,
          ~paymentMethod="wallet",
          ~paymentMethodType="google_pay",
        )->Option.isSome

        if isApplePayPresent || isGooglePayPresent {
          // Install the ApplePaySession proxy and schedule the TrustPayApi patch
          // BEFORE the TrustPay script tag is appended to the DOM.
          ApplePayInterceptor.initializeApplePayInterceptor()

          if (
            Window.querySelectorAll(`script[src="https://tpgw.trustpay.eu/js/v1.js"]`)->Array.length === 0 &&
              Window.querySelectorAll(`script[src="https://test-tpgw.trustpay.eu/js/v1.js"]`)->Array.length === 0
          ) {
            let trustPayScriptURL =
              publishableKey->String.startsWith("pk_prd_")
                ? "https://tpgw.trustpay.eu/js/v1.js"
                : "https://test-tpgw.trustpay.eu/js/v1.js"
            let trustPayScript = Window.createElement("script")
            logger.setLogInfo(~value="TrustPay Script Loading", ~eventName=TRUSTPAY_SCRIPT)
            mountedIframeRef->Window.iframePostMessage(
              [("trustPayScriptStatus", "loading"->JSON.Encode.string)]->Dict.fromArray,
              ~targetOrigin=sdkOrigin,
            )
            trustPayScript->Window.elementSrc(trustPayScriptURL)
            trustPayScript->Window.elementOnerror(_ => {
              logger.setLogError(
                ~value="ERROR DURING LOADING TRUSTPAY APPLE PAY",
                ~eventName=TRUSTPAY_SCRIPT,
                // ~internalMetadata=err->formatException->JSON.stringify,
              )
              mountedIframeRef->Window.iframePostMessage(
                [("trustPayScriptStatus", "failed"->JSON.Encode.string)]->Dict.fromArray,
                ~targetOrigin=sdkOrigin,
              )
            })
            trustPayScript->Window.elementOnload(_ => {
              logger.setLogInfo(~value="TrustPay Script Loaded", ~eventName=TRUSTPAY_SCRIPT)
              mountedIframeRef->Window.iframePostMessage(
                [("trustPayScriptStatus", "loaded"->JSON.Encode.string)]->Dict.fromArray,
                ~targetOrigin=sdkOrigin,
              )
            })
            Window.body->Window.appendChild(trustPayScript)
          } else {
            mountedIframeRef->Window.iframePostMessage(
              [("trustPayScriptStatus", "loaded"->JSON.Encode.string)]->Dict.fromArray,
              ~targetOrigin=sdkOrigin,
            )
          }
        }

        // Dev/test preload override — reads against the clientList-shaped
        // JSON now, keeping its own existing key name unchanged.
        let paymentMethodList = preloadSDKWithParams->getJsonFromDict("paymentMethodsList", json)
        // When the merchant has disabled saved payment methods, strip
        // customer_payment_methods from the outgoing payload before it ever
        // reaches the iframe's JS runtime, so saved-card data is never sent
        // at all in that case. A single "clientList" message is always sent
        // (never a second, duplicate one) so the receiving handler only ever
        // runs once per update.
        let outgoingPaymentMethodList = if disableSavedPaymentMethods {
          let strippedDict = paymentMethodList->getDictFromJson->Dict.copy
          strippedDict->Dict.set("customer_payment_methods", []->JSON.Encode.array)
          strippedDict->JSON.Encode.object
        } else {
          paymentMethodList
        }
        let msg = [("clientList", outgoingPaymentMethodList)]->Dict.fromArray
        mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
        Promise.resolve()
      })
    }

    // Top-level session tokens forwarder for updateIntent use.
    // The full forwardSessionTokensToIframe (with wallet client setup) is inside mountPostMessage.
    let forwardSessionTokensDataToIframe = mountedIframeRef => {
      sessionTokensDataPromise.contents->Promise.then(json => {
        let sessionTokens = preloadSDKWithParams->getJsonFromDict("sessionTokens", json)
        let msg = [("sessions", sessionTokens)]->Dict.fromArray
        mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
        Promise.resolve()
      })
    }

    let forwardSdkConfigsDataToIframe = mountedIframeRef => {
      sdkConfigsDataPromise.contents->Promise.then(json => {
        let sdkConfigs = preloadSDKWithParams->getJsonFromDict("sdkConfigs", json)
        let msg = [("sdkConfigs", sdkConfigs)]->Dict.fromArray
        mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
        Promise.resolve()
      })
    }

    if !isTestMode && !hasSdkAuthorization && !clientSecretReMatch {
      manageErrorWarning(
        INVALID_FORMAT,
        ~dynamicStr="clientSecret is expected to be in format ******_secret_*****",
        ~logger,
      )
    }

    let setElementIframeRef = ref => {
      iframeRef->Array.push(ref)->ignore
      setIframeRef(ref)
    }
    let getElement = componentName => {
      WidgetRegistry.getMountedElement(iframeRef, componentName)
      ->Option.orElse(savedPaymentElement->Dict.get(componentName))
    }
    let update = newOptions => {
      let newOptionsDict = newOptions->getDictFromJson
      newOptionsDict->logAppearance(~trigger="update")
      switch newOptionsDict->Dict.get("locale") {
      | Some(val) => localOptions->Dict.set("locale", val)
      | None => ()
      }
      switch newOptionsDict->Dict.get("appearance") {
      | Some(val) => localOptions->Dict.set("appearance", val)
      | None => ()
      }
      switch newOptionsDict->Dict.get("clientSecret") {
      | Some(val) => localOptions->Dict.set("clientSecret", val)
      | None => ()
      }
      switch newOptionsDict->Dict.get("sdkAuthorization") {
      | Some(val) => localOptions->Dict.set("sdkAuthorization", val)
      | None => ()
      }

      iframeRef->Array.forEach(iframe => {
        let message =
          [
            ("ElementsUpdate", true->JSON.Encode.bool),
            ("options", newOptionsDict->JSON.Encode.object),
          ]->Dict.fromArray
        iframe->Window.iframePostMessage(message, ~targetOrigin=sdkOrigin)
      })
    }
    let fetchUpdates = () => {
      Promise.make((resolve, _) => {
        setTimeout(() => resolve(Dict.make()->JSON.Encode.object), 1000)->ignore
      })
    }

    let updateIntent = async (callback: unit => promise<JSON.t>) => {
      open UpdateIntentHelpersNew

      if isUpdateIntentInProgress.contents {
        updateIntentInProgressResponse()
      } else {
        let getUpdateFrames = () =>
          paymentContextFrames->Option.mapOr(iframeRef, frames => frames.contents)->connectedFrames
        // Show overlay only on payment element iframes (CVC/expressCheckout don't handle overlay)
        setOverlayLoading(getUpdateFrames()->paymentFrames, true)

        let response = await performUpdateIntent(
          ~isUpdateIntentInProgress,
          ~clientSecretRef,
          ~sdkAuthorizationRef,
          ~sessionTokensDataPromise,
          ~sdkConfigsDataPromise,
          ~clientListDataPromise,
          ~getIframes=getUpdateFrames,
          ~callback,
          ~publishableKey,
          ~sdkSessionId,
          ~endpoint,
          ~customPodUri,
          ~isTestMode,
          ~isSdkParamsEnabled,
          ~selectorString=localSelectorString,
          ~shouldWaitForReady=true,
          ~logger,
          ~onPaymentContextChange,
        )

        // Only forward data and update tax calculation if updateIntent succeeded
        let isSuccess = response->getDictFromJson->getString("status", "") === "succeeded"

        if isSuccess {
          // Extract isTaxCalculationEnabled from latest clientList response.
          // clientList nests this under intent_data.
          clientListDataPromise.contents
          ->Promise.then(json => {
            isTaxCalculationEnabled.contents =
              json
              ->getDictFromJson
              ->getDictFromDict("intent_data")
              ->getBool("is_tax_calculation_enabled", false)
            Promise.resolve(json)
          })
          ->Promise.catch(_ => Promise.resolve(JSON.Encode.null))
          ->ignore

          // Forward fresh data to all Elements iframes (reusing existing forward functions)
          let _ = await Promise.all(
            getUpdateFrames()->Array.map(iframe => {
              Promise.all([
                forwardPaymentMethodsToIframe(iframe, ~disableSavedPaymentMethods=false),
                forwardSessionTokensDataToIframe(iframe),
                forwardSdkConfigsDataToIframe(iframe),
              ])
            }),
          )
        }

        // Always hide overlay on payment element iframes
        setOverlayLoading(getUpdateFrames()->paymentFrames, false)

        response
      }
    }

    let create = (componentTypeOrOptions: JSON.t, legacyOptions: Nullable.t<JSON.t>) => {
      let (componentType, newOptions) = parseComponentTypeAndOptions(
        ~componentTypeOrOptions,
        ~legacyOptions,
        ~defaultComponentType="payment",
      )
      componentType == "" ? manageErrorWarning(REQUIRED_PARAMETER, ~dynamicStr="type", ~logger) : ()
      let otherElements = componentType->isOtherElements
      switch componentType {
      | "card"
      | "cardNumber"
      | "cardExpiry"
      | "cardCvc"
      | "paymentMethodCollect"
      | "googlePay"
      | "payPal"
      | "applePay"
      | "klarna"
      | "expressCheckout"
      | "paze"
      | "samsungPay"
      | "paymentMethodsManagement"
      | "payment" => ()
      | str => Console.warn(`Unknown Key: ${str} type in create`)
      }

      let mountPostMessage = (
        mountedIframeRef,
        selectorString,
        sdkHandleOneClickConfirmPayment,
        newOptions,
      ) => {
        open Promise

        let redirectionFlagsDict =
          [
            ("shouldUseTopRedirection", JSON.Encode.bool(redirectionFlags.shouldUseTopRedirection)),
            (
              "shouldRemoveBeforeUnloadEvents",
              JSON.Encode.bool(redirectionFlags.shouldRemoveBeforeUnloadEvents),
            ),
          ]->Dict.fromArray

        let subscriptionEventsVal =
          newOptions
          ->getDictFromJson
          ->Dict.get("subscriptionEvents")
          ->Option.getOr(JSON.Encode.null)

        let widgetAppearance = CardFormGroupShared.resolveFieldAppearance(
          ~fieldOptionsDict=newOptions->getDictFromJson,
          ~groupAppearance=appearance,
        )

        let widgetOptions =
          [
            ("clientSecret", clientSecretRef.contents->JSON.Encode.string),
            ("sdkAuthorization", sdkAuthorizationRef.contents->JSON.Encode.string),
            ("appearance", widgetAppearance),
            ("locale", locale),
            ("loader", loader),
            ("fonts", fonts),
            ("redirectionFlags", redirectionFlagsDict->JSON.Encode.object),
            ("subscriptionEvents", subscriptionEventsVal),
          ]->getJsonFromArrayOfJson
        let message =
          [
            (
              "paymentElementCreate",
              componentType->getIsComponentTypeForPaymentElementCreate->JSON.Encode.bool,
            ),
            ("otherElements", otherElements->JSON.Encode.bool),
            ("options", newOptions),
            ("componentType", componentType->JSON.Encode.string),
            ("paymentOptions", widgetOptions),
            ("iframeId", selectorString->JSON.Encode.string),
            ("publishableKey", publishableKey->JSON.Encode.string),
            ("endpoint", endpoint->JSON.Encode.string),
            ("sdkSessionId", sdkSessionId->JSON.Encode.string),
            ("blockConfirm", blockConfirm->JSON.Encode.bool),
            ("customPodUri", customPodUri->JSON.Encode.string),
            ("sdkHandleOneClickConfirmPayment", sdkHandleOneClickConfirmPayment->JSON.Encode.bool),
            ("analyticsMetadata", analyticsMetadata),
            ("launchTime", launchTime->JSON.Encode.float),
            ("customBackendUrl", customBackendUrl->JSON.Encode.string),
            ("isTestMode", isTestMode->JSON.Encode.bool),
            (
              "isPaymentButtonHandlerProvided",
              LoaderPaymentElement.hasPaymentButtonHandler(mountedIframeRef)->JSON.Encode.bool,
            ),
            (
              "isPaymentCompleteHandlerProvided",
              LoaderPaymentElement.hasPaymentCompleteHandler(mountedIframeRef)->JSON.Encode.bool,
            ),
          ]->Dict.fromArray

        let wallets = PaymentType.getWallets(newOptions->getDictFromJson, "wallets", logger)

        let handleApplePayMounted = (event: Types.event) => {
          let json = event.data->anyTypeToJson
          let dict = json->getDictFromJson
          let componentName = getString(dict, "componentName", "payment")
          let postApplePayUnavailable = () =>
            mountedIframeRef->Window.iframePostMessage(
              [("applePayCanMakePayments", false->JSON.Encode.bool)]->Dict.fromArray,
              ~targetOrigin=sdkOrigin,
            )

          if dict->Dict.get("applePayMounted")->Option.isSome {
            if (
              switch wallets.applePay {
              | ApplePayConfigString(Auto) | ApplePayConfigObj({display: Auto}) => true
              | _ => false
              }
            ) {
              switch ApplePayTypes.sessionForApplePay->Nullable.toOption {
              | Some(session) =>
                try {
                  if session.canMakePayments() {
                    let msg = [
                      ("hyperApplePayCanMakePayments", true->JSON.Encode.bool),
                      ("walletRoutingId", walletRouteId(mountedIframeRef)->JSON.Encode.string),
                      ("componentName", componentName->JSON.Encode.string),
                    ]
                    messageTopWindow(msg, ~targetOrigin=Window.selfOrigin)
                  } else {
                    Console.error("CANNOT MAKE PAYMENT USING APPLE PAY")
                    logger.setLogInfo(
                      ~value="CANNOT MAKE PAYMENT USING APPLE PAY",
                      ~eventName=APPLE_PAY_FLOW,
                      ~paymentMethod="APPLE_PAY",
                      ~logType=ERROR,
                    )
                    postApplePayUnavailable()
                  }
                } catch {
                | exn => {
                    let exnString = exn->anyTypeToJson->JSON.stringify
                    Console.error("CANNOT MAKE PAYMENT USING APPLE PAY: " ++ exnString)
                    logger.setLogInfo(
                      ~value=exnString,
                      ~eventName=APPLE_PAY_FLOW,
                      ~paymentMethod="APPLE_PAY",
                      ~logType=ERROR,
                    )
                    postApplePayUnavailable()
                  }
                }
              | None => postApplePayUnavailable()
              }
            } else {
              logger.setLogInfo(
                ~value="ApplePay is set as 'never' by merchant",
                ~eventName=APPLE_PAY_FLOW,
                ~paymentMethod="APPLE_PAY",
                ~logType=INFO,
              )
              postApplePayUnavailable()
            }
          } else if dict->Dict.get("applePayCanMakePayments")->Option.isSome {
            let applePayCanMakePayments = getBool(dict, "applePayCanMakePayments", false)

            if applePayCanMakePayments {
              try {
                let msg = [("applePayCanMakePayments", true->JSON.Encode.bool)]->Dict.fromArray

                mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
              } catch {
              | exn => {
                  let exnString = exn->anyTypeToJson->JSON.stringify
                  Console.error("CANNOT MAKE PAYMENT USING APPLE PAY: " ++ exnString)
                  logger.setLogInfo(
                    ~value=exnString,
                    ~eventName=APPLE_PAY_FLOW,
                    ~paymentMethod="APPLE_PAY",
                    ~logType=ERROR,
                  )
                }
              }
            }
          }
        }

        let isApplePaySession = session => {
          let walletName = session->getDictFromJson->getString("wallet_name", "")
          walletName === "apple_pay" || walletName === "applepay"
        }

        let isApplePayScriptMissing =
          componentType->getIsComponentTypeForPaymentElementCreate &&
          !WalletScripts.isAvailable(ApplePay) &&
          switch wallets.applePay {
          | ApplePayConfigString(Auto) | ApplePayConfigObj({display: Auto}) => true
          | _ => false
          }

        // Iframes ask about Apple Pay before the session is known, so the answer has to wait
        // for the session when the script was not preloaded.
        let handleApplePayMessage = (event: Types.event) => {
          let isMountMessage =
            event.data->anyTypeToJson->getDictFromJson->Dict.get("applePayMounted")->Option.isSome

          if isMountMessage && isApplePayScriptMissing {
            sessionTokensDataPromise.contents
            ->then(json => {
              let isApplePayInSession =
                json
                ->getDictFromJson
                ->SessionsType.getSessionsTokenJson("session_token")
                ->Array.some(isApplePaySession)
              if isApplePayInSession {
                WalletScripts.whenReady(ApplePay, ~logger, () => {
                  ApplePayInterceptor.initializeApplePayInterceptor()
                  handleApplePayMounted(event)
                })
              } else {
                handleApplePayMounted(event)
              }
              resolve()
            })
            ->catch(_ => {
              handleApplePayMounted(event)
              resolve()
            })
            ->ignore
          } else {
            handleApplePayMounted(event)
          }
        }

        let handleGooglePayThirdPartyFlow = (event: Types.event) => {
          let json = event.data->anyTypeToJson
          let dict = json->getDictFromJson

          switch dict->Dict.get("googlePayThirdPartyFlow") {
          | Some(googlePayThirdPartyOptSession) => {
              let googlePayThirdPartySession = googlePayThirdPartyOptSession->getDictFromJson

              let baseDetails = {
                "apiVersion": 2,
                "apiVersionMinor": 0,
                "environment": publishableKey->String.startsWith("pk_prd_") ? "PRODUCTION" : "TEST",
              }

              let paymentDataRequest = GooglePayType.assign2(
                Dict.make()->JSON.Encode.object,
                baseDetails->anyTypeToJson,
              )

              let googlePayRequest =
                paymentDataRequest->GooglePayType.jsonToPaymentRequestDataType(
                  googlePayThirdPartySession,
                )

              let connector =
                googlePayThirdPartySession
                ->Dict.get("connector")
                ->Option.getOr(JSON.Encode.null)
                ->JSON.Decode.string
                ->Option.getOr("")

              try {
                switch connector {
                | "trustpay" => {
                    let secrets =
                      googlePayThirdPartySession->getJsonFromDict("secrets", JSON.Encode.null)

                    let payment = secrets->getDictFromJson->getString("payment", "")

                    let trustpay = trustPayApi(secrets)

                    let polling =
                      delay(2000)->then(_ =>
                        PaymentHelpers.pollRetrievePaymentIntent(
                          ~headers=Dict.make(),
                          clientSecretRef.contents,
                          ~publishableKey,
                          ~logger,
                          ~customPodUri,
                          ~isForceSync=true,
                          ~sdkAuthorization=Some(sdkAuthorizationRef.contents),
                        )
                      )
                    let executeGooglePayment = trustpay.executeGooglePayment(
                      payment,
                      googlePayRequest,
                    )
                    let timeOut = delay(600000)->then(_ => {
                      let errorMsg =
                        [("error", "Request Timed Out"->JSON.Encode.string)]->getJsonFromArrayOfJson
                      reject(JsExn.anyToExnInternal(errorMsg))
                    })

                    Promise.race([polling, executeGooglePayment, timeOut])
                    ->then(_ => {
                      logger.setLogInfo(
                        ~value="TrustPay GooglePay Response",
                        // ~internalMetadata=res->JSON.stringify,
                        ~eventName=GOOGLE_PAY_FLOW,
                        ~paymentMethod="GOOGLE_PAY",
                      )
                      let value = "Payment Data Filled: New Payment Method"
                      logger.setLogInfo(
                        ~value,
                        ~eventName=PAYMENT_DATA_FILLED,
                        ~paymentMethod="GOOGLE_PAY",
                      )
                      let msg = [("googlePaySyncPayment", true->JSON.Encode.bool)]->Dict.fromArray
                      event.source->Window.postMessage(
                        msg->JSON.Encode.object->JSON.stringify,
                        event.origin,
                      )
                      resolve()
                    })
                    ->catch(err => {
                      let exceptionMessage = err->formatException->JSON.stringify
                      logger.setLogInfo(
                        ~value=exceptionMessage,
                        ~eventName=GOOGLE_PAY_FLOW,
                        ~paymentMethod="GOOGLE_PAY",
                        ~logType=ERROR,
                        ~logCategory=USER_ERROR,
                      )
                      let msg = [("googlePaySyncPayment", true->JSON.Encode.bool)]->Dict.fromArray
                      event.source->Window.postMessage(
                        msg->JSON.Encode.object->JSON.stringify,
                        event.origin,
                      )
                      resolve()
                    })
                    ->ignore
                  }
                | _ =>
                  logger.setLogInfo(
                    ~value="Connector Not Found",
                    ~eventName=GOOGLE_PAY_FLOW,
                    ~paymentMethod="GOOGLE_PAY",
                  )
                }
              } catch {
              | err => {
                  let exceptionMessage = err->formatException->JSON.stringify
                  logger.setLogInfo(
                    ~value=exceptionMessage,
                    ~eventName=GOOGLE_PAY_FLOW,
                    ~paymentMethod="GOOGLE_PAY",
                    ~logType=ERROR,
                    ~logCategory=USER_ERROR,
                  )
                  let msg = [("googlePaySyncPayment", true->JSON.Encode.bool)]->Dict.fromArray
                  event.source->Window.postMessage(
                    msg->JSON.Encode.object->JSON.stringify,
                    event.origin,
                  )
                }
              }
            }
          | _ => ()
          }
        }

        let handleApplePayThirdPartyFlow = (event: Types.event) => {
          let json = event.data->anyTypeToJson
          let dict = json->getDictFromJson
          switch dict->Dict.get("applePayButtonClicked") {
          | Some(val) =>
            if val->JSON.Decode.bool->Option.getOr(false) {
              let applePaySessionTokenData =
                dict
                ->Dict.get("applePayPresent")
                ->Option.flatMap(JSON.Decode.object)
                ->Option.getOr(Dict.make())

              let isDelayedSessionToken =
                applePaySessionTokenData
                ->Dict.get("delayed_session_token")
                ->Option.getOr(JSON.Encode.null)
                ->JSON.Decode.bool
                ->Option.getOr(false)

              if isDelayedSessionToken {
                logger.setLogInfo(
                  ~value="Delayed Session Token Flow",
                  ~eventName=APPLE_PAY_FLOW,
                  ~paymentMethod="APPLE_PAY",
                )

                let connector =
                  applePaySessionTokenData
                  ->Dict.get("connector")
                  ->Option.getOr(JSON.Encode.null)
                  ->JSON.Decode.string
                  ->Option.getOr("")

                switch connector {
                | "trustpay" =>
                  logger.setLogInfo(
                    ~value="TrustPay Connector Flow",
                    ~eventName=APPLE_PAY_FLOW,
                    ~paymentMethod="APPLE_PAY",
                  )

                  // Bind a safe closure over mountedIframeRef so the interceptor can post
                  // "applePayConfirmRequest" back to the iframe during onvalidatemerchant.
                  ApplePayInterceptor.setPostToIframe(
                    ~isTrustedResponse=ev =>
                      mountedIframeRef
                      ->Nullable.toOption
                      ->Option.map(iframe =>
                        PaymentMessageSecurity.isExpectedSender(
                          ~source=iframe->Window.contentWindow,
                          ~origin=sdkOrigin,
                          ~eventSource=ev.source,
                          ~eventOrigin=ev.origin,
                        )
                      )
                      ->Option.getOr(false),
                    msg => mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin),
                  )

                  let secrets =
                    applePaySessionTokenData
                    ->Dict.get("session_token_data")
                    ->Option.getOr(JSON.Encode.null)
                    ->JSON.Decode.object
                    ->Option.getOr(Dict.make())
                    ->Dict.get("secrets")
                    ->Option.getOr(Dict.make()->JSON.Encode.object)

                  let paymentRequest =
                    applePaySessionTokenData
                    ->Dict.get("payment_request_data")
                    ->Option.flatMap(JSON.Decode.object)
                    ->Option.getOr(Dict.make())
                    ->ApplePayTypes.jsonToPaymentRequestDataType

                  let payment =
                    secrets
                    ->JSON.Decode.object
                    ->Option.getOr(Dict.make())
                    ->Dict.get("payment")
                    ->Option.getOr(JSON.Encode.null)
                    ->JSON.Decode.string
                    ->Option.getOr("")

                  clientListDataPromise.contents
                  ->then(paymentMethodsJson => {
                    let pmDict = paymentMethodsJson->getDictFromJson
                    let currencyCode =
                      pmDict->getDictFromDict("intent_data")->getString("currency", "EUR")
                    let amountInt = pmDict->getDictFromDict("intent_data")->getInt("amount", 0)
                    let amountStr = amountInt->Int.toString //<...>//
                    try {
                      let newSecrets = secrets //<...>//
                      let newPaymentRequest = paymentRequest //<...>//
                      let trustpay = trustPayApi(newSecrets)
                      trustpay.finishApplePaymentV2(
                        payment, //<...>//
                        newPaymentRequest,
                        Window.Location.hostname,
                      )
                      ->then(_ => {
                        let value = "Payment Data Filled: New Payment Method"
                        logger.setLogInfo(
                          ~value,
                          ~eventName=PAYMENT_DATA_FILLED,
                          ~paymentMethod="APPLE_PAY",
                        )
                        logger.setLogInfo(
                          ~value="TrustPay ApplePay Success Response",
                          ~eventName=APPLE_PAY_FLOW,
                          ~paymentMethod="APPLE_PAY",
                        )
                        let msg = [("applePaySyncPayment", true->JSON.Encode.bool)]->Dict.fromArray
                        mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
                        ApplePayInterceptor.clearPostToIframe()
                        resolve()
                      })
                      ->catch(err => {
                        let exceptionMessage = err->formatException->JSON.stringify
                        logger.setLogInfo(
                          ~eventName=APPLE_PAY_FLOW,
                          ~paymentMethod="APPLE_PAY",
                          ~value=exceptionMessage,
                        )
                        let msg = [("applePaySyncPayment", true->JSON.Encode.bool)]->Dict.fromArray
                        mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
                        ApplePayInterceptor.clearPostToIframe()
                        resolve()
                      })
                    } catch {
                    | exn => {
                        let exnStr = exn->formatException->JSON.stringify
                        logger.setLogInfo(
                          ~value=exnStr,
                          ~eventName=APPLE_PAY_FLOW,
                          ~paymentMethod="APPLE_PAY",
                        )
                        let msg = [("applePaySyncPayment", true->JSON.Encode.bool)]->Dict.fromArray
                        mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
                        ApplePayInterceptor.clearPostToIframe()
                        resolve()
                      }
                    }
                  })
                  ->catch(_ => resolve())
                  ->ignore
                | _ =>
                  logger.setLogInfo(
                    ~value="Connector Not Found",
                    ~eventName=APPLE_PAY_FLOW,
                    ~paymentMethod="APPLE_PAY",
                  )
                }
              } else {
                logger.setLogInfo(
                  ~value="Third party ApplePay session token flow",
                  ~eventName=APPLE_PAY_FLOW,
                  ~paymentMethod="APPLE_PAY",
                )
                let connector = dict->Utils.getString("connector", "")
                let authToken = dict->Utils.getString("authToken", "")
                let applePayPaymentRequest = dict->Utils.getDictFromDict("applePayPaymentRequest")
                switch connector {
                | "braintree" =>
                  logger.setLogInfo(
                    ~value="Braintree Applepay Flow",
                    ~eventName=APPLE_PAY_FLOW,
                    ~paymentMethod="APPLE_PAY",
                  )
                  ApplePayHelpers.handleApplePayBraintreeClick(
                    authToken,
                    applePayPaymentRequest,
                    selectorString,
                    logger,
                    event,
                  )
                | _ =>
                  logger.setLogInfo(
                    ~value="Connector Not Found",
                    ~eventName=APPLE_PAY_FLOW,
                    ~paymentMethod="APPLE_PAY",
                  )
                }
              }
            } else {
              ()
            }
          | None => ()
          }
        }

        let processPollStatusMessage = (ev: Types.event) => {
          let eventDataObject = ev.data->anyTypeToJson
          switch eventDataObject->getOptionalJsonFromJson("confirmParams") {
          | Some(obj) => redirect := obj->getDictFromJson->getString("redirect", "if_required")
          | None => ()
          }

          let handleRetrievePaymentResponse = json => {
            let dict = json->getDictFromJson
            let status = dict->getString("status", "")
            let returnUrl = dict->getString("return_url", "")
            let redirectUrl = `${returnUrl}?payment_intent_client_secret=${clientSecretRef.contents}&status=${status}`
            if (
              redirect.contents === "always" &&
                Utils.replaceRootHref(redirectUrl, redirectionFlags, ~logger)
            ) {
              resolve(JSON.Encode.null)
            } else {
              onSubmitResponse(
                mountedIframeRef,
                [
                  ("submitSuccessful", true->JSON.Encode.bool),
                  ("data", json),
                  ("url", redirectUrl->JSON.Encode.string),
                ]->getJsonFromArrayOfJson,
              )
              resolve(json)
            }
          }

          let pollStatusWrapper = dict => {
            let pollId = dict->getString("poll_id", "")
            let interval =
              dict->getString("delay_in_secs", "")->Int.fromString->Option.getOr(1) * 1000
            let count = dict->getString("frequency", "")->Int.fromString->Option.getOr(5)
            let url = dict->getString("return_url_with_query_params", "")

            let handleErrorResponse = err => {
              if redirect.contents === "always" {
                Utils.replaceRootHref(url, redirectionFlags, ~logger)->ignore
              }
              onSubmitResponse(
                mountedIframeRef,
                [
                  ("submitSuccessful", false->JSON.Encode.bool),
                  ("error", err->anyTypeToJson),
                  ("url", url->JSON.Encode.string),
                ]->getJsonFromArrayOfJson,
              )
            }

            PaymentHelpers.pollStatus(
              ~publishableKey,
              ~customPodUri,
              ~pollId,
              ~interval,
              ~count,
              ~returnUrl=url,
              ~logger,
              ~sdkAuthorization=Some(sdkAuthorizationRef.contents),
            )
            ->then(_ => {
              PaymentHelpers.retrievePaymentIntent(
                clientSecretRef.contents,
                ~publishableKey,
                ~logger,
                ~customPodUri,
                ~isForceSync=true,
                ~sdkAuthorization=Some(sdkAuthorizationRef.contents),
              )
              ->then(json => json->handleRetrievePaymentResponse)
              ->catch(err => {
                err->handleErrorResponse
                resolve(err->anyTypeToJson)
              })
              ->ignore
              ->resolve
            })
            ->catch(err => {
              err->handleErrorResponse
              resolve()
            })
            ->finally(_ =>
              messageCurrentWindow([
                ("fullscreen", false->JSON.Encode.bool),
                ("iframeId", selectorString->JSON.Encode.string),
              ])
            )
          }

          switch eventDataObject->getOptionalJsonFromJson("poll_status") {
          | Some(val) => {
              messageCurrentWindow([
                ("fullscreen", true->JSON.Encode.bool),
                ("param", "paymentloader"->JSON.Encode.string),
                ("iframeId", selectorString->JSON.Encode.string),
              ])
              let dict = val->getDictFromJson
              pollStatusWrapper(dict)->then(_ => resolve())->catch(_ => resolve())->ignore
            }
          | None => ()
          }

          let retrievePaymentIntentWrapper = redirectUrl => {
            PaymentHelpers.retrievePaymentIntent(
              clientSecretRef.contents,
              ~publishableKey,
              ~logger,
              ~customPodUri,
              ~isForceSync=true,
              ~sdkAuthorization=Some(sdkAuthorizationRef.contents),
            )
            ->then(json => json->handleRetrievePaymentResponse)
            ->catch(err => {
              if (
                redirect.contents === "always" &&
                  Utils.replaceRootHref(
                    redirectUrl->JSON.Decode.string->Option.getOr(""),
                    redirectionFlags,
                    ~logger,
                  )
              ) {
                resolve(JSON.Encode.null)
              } else {
                onSubmitResponse(
                  mountedIframeRef,
                  [
                    ("submitSuccessful", false->JSON.Encode.bool),
                    ("error", err->anyTypeToJson),
                    ("url", redirectUrl),
                  ]->getJsonFromArrayOfJson,
                )
                resolve(err->anyTypeToJson)
              }
            })
            ->finally(_ =>
              messageCurrentWindow([
                ("fullscreen", false->JSON.Encode.bool),
                ("iframeId", selectorString->JSON.Encode.string),
              ])
            )
          }

          switch eventDataObject->getOptionalJsonFromJson("openurl_if_required") {
          | Some(redirectUrl) =>
            messageCurrentWindow([
              ("fullscreen", true->JSON.Encode.bool),
              ("param", "paymentloader"->JSON.Encode.string),
              ("iframeId", selectorString->JSON.Encode.string),
            ])
            retrievePaymentIntentWrapper(redirectUrl)
            ->then(_ => resolve())
            ->catch(_ => resolve())
            ->ignore

          | None => ()
          }
        }

        let handlePollStatusMessage = (ev: Types.event) => {
          let fromWidget =
            mountedIframeRef
            ->Nullable.toOption
            ->Option.mapOr(false, frame => ev.source === frame->Window.contentWindow)
          if (
            isTrustedRedirectMessage(ev) &&
            (fromWidget || WidgetRegistry.ownsOverlaySource(ev.source, mountedIframeRef))
          ) {
            processPollStatusMessage(ev)
          }
        }
        addWalletMessageListener(
          mountedIframeRef,
          handleApplePayMessage,
          "onApplePayMount",
          ~allowSelf=true,
        )
        addFrameMessageListener(
          mountedIframeRef,
          handlePollStatusMessage,
          `onPollStatusMsg-${selectorString}`,
        )
        addWalletMessageListener(
          mountedIframeRef,
          handleGooglePayThirdPartyFlow,
          "onGooglePayThirdParty",
        )
        addWalletMessageListener(
          mountedIframeRef,
          handleApplePayThirdPartyFlow,
          "onApplePayThirdParty",
        )

        let forwardSessionTokensToIframe = mountedIframeRef => {
          sessionTokensDataPromise.contents
          ->then(json => {
            let sessionsArr =
              json
              ->JSON.Decode.object
              ->Option.getOr(Dict.make())
              ->SessionsType.getSessionsTokenJson("session_token")

            let applePayPresent = sessionsArr->Array.find(isApplePaySession)
            if !(applePayPresent->Option.isSome) {
              let msg = [("applePaySessionObjNotPresent", true->JSON.Encode.bool)]->Dict.fromArray
              mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
            } else {
              let isApplePayBraintreePresent =
                applePayPresent->getOptionsDict->getString("connector", "") === "braintree"
              if isApplePayBraintreePresent {
                BraintreeHelpers.loadBraintreeApplePayScripts(logger)
              }
            }
            let googlePayPresent = sessionsArr->Array.find(item => {
              let x =
                item
                ->JSON.Decode.object
                ->Option.flatMap(
                  x => {
                    x->Dict.get("wallet_name")
                  },
                )
                ->Option.flatMap(JSON.Decode.string)
                ->Option.getOr("")
              x === "google_pay" || x === "googlepay"
            })
            let samsungPayPresent = sessionsArr->Array.find(item => {
              let walletName = item->getDictFromJson->getString("wallet_name", "")
              walletName === "samsung_pay" || walletName === "samsungpay"
            })

            if (
              componentType->getIsComponentTypeForPaymentElementCreate &&
                applePayPresent->Option.isSome
            ) {
              let handleApplePayMessages = (applePayEvent: Types.event) => {
                let json = applePayEvent.data->anyTypeToJson
                let dict = json->getDictFromJson
                let componentName = dict->getString("componentName", "payment")
                let connector = dict->Utils.getString("connector", "")
                let isThirdPartyFlow =
                  ApplePayHelpers.thirdPartyApplePayConnectors->Array.includes(connector)

                switch (
                  dict->Dict.get("applePayButtonClicked"),
                  dict->Dict.get("applePayPaymentRequest"),
                  dict
                  ->Dict.get("isTaxCalculationEnabled")
                  ->Option.flatMap(JSON.Decode.bool)
                  ->Option.getOr(false),
                ) {
                | (Some(val), Some(paymentRequest), isTaxCalculationEnabled) =>
                  if val->JSON.Decode.bool->Option.getOr(false) {
                    let isDelayedSessionToken =
                      applePayPresent
                      ->Option.flatMap(JSON.Decode.object)
                      ->Option.getOr(Dict.make())
                      ->Dict.get("delayed_session_token")
                      ->Option.getOr(JSON.Encode.null)
                      ->JSON.Decode.bool
                      ->Option.getOr(false)
                    if !isDelayedSessionToken && !isThirdPartyFlow {
                      logger.setLogInfo(
                        ~value="Normal Session Token Flow",
                        ~eventName=APPLE_PAY_FLOW,
                        ~paymentMethod="APPLE_PAY",
                      )

                      let isSavedMethodsFlow = dict->getBool("isSavedMethodsFlow", false)

                      let msg = [
                        ("hyperApplePayButtonClicked", true->JSON.Encode.bool),
                        ("walletRoutingId", walletRouteId(mountedIframeRef)->JSON.Encode.string),
                        ("paymentRequest", paymentRequest),
                        ("applePayPresent", applePayPresent->Option.getOr(JSON.Encode.null)),
                        ("clientSecret", clientSecretRef.contents->JSON.Encode.string),
                        ("publishableKey", publishableKey->JSON.Encode.string),
                        ("sdkAuthorization", sdkAuthorizationRef.contents->JSON.Encode.string),
                        ("isTaxCalculationEnabled", isTaxCalculationEnabled->JSON.Encode.bool),
                        ("sdkSessionId", sdkSessionId->JSON.Encode.string),
                        ("analyticsMetadata", analyticsMetadata),
                        ("componentName", componentName->JSON.Encode.string),
                        ("isSavedMethodsFlow", isSavedMethodsFlow->JSON.Encode.bool),
                      ]
                      messageTopWindow(msg, ~targetOrigin=Window.selfOrigin)
                    }
                  }
                | _ => ()
                }

                if dict->Dict.get("applePayPaymentToken")->Option.isSome {
                  let token = dict->getJsonFromDict("applePayPaymentToken", JSON.Encode.null)
                  let billingContact =
                    dict->getJsonFromDict("applePayBillingContact", JSON.Encode.null)
                  let shippingContact =
                    dict->getJsonFromDict("applePayShippingContact", JSON.Encode.null)
                  let isSavedMethodsFlow = dict->getBool("isSavedMethodsFlow", false)

                  let msg =
                    [
                      ("applePayPaymentToken", token),
                      ("applePayBillingContact", billingContact),
                      ("applePayShippingContact", shippingContact),
                      ("isSavedMethodsFlow", isSavedMethodsFlow->JSON.Encode.bool),
                    ]->Dict.fromArray

                  mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
                }

                if dict->Dict.get("showApplePayButton")->Option.isSome {
                  let msg =
                    [
                      ("showApplePayButton", true->JSON.Encode.bool),
                      (
                        "isApplePaySheetCancelled",
                        dict->getBool("isApplePaySheetCancelled", false)->JSON.Encode.bool,
                      ),
                      (
                        "isSavedMethodsFlow",
                        dict->getBool("isSavedMethodsFlow", false)->JSON.Encode.bool,
                      ),
                    ]->Dict.fromArray

                  mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
                }
              }

              addWalletMessageListener(
                mountedIframeRef,
                handleApplePayMessages,
                "onApplePayMessages",
                ~allowSelf=true,
              )
            }
            if (
              componentType->getIsComponentTypeForPaymentElementCreate &&
              googlePayPresent->Option.isSome &&
              switch wallets.googlePay {
              | GooglePayConfigString(Auto) | GooglePayConfigObj({display: Auto}) => true
              | _ => false
              }
            ) {
              WalletScripts.whenReady(GooglePay, ~logger, () => {
                let dict = json->getDictFromJson
                let sessionObj = SessionsType.itemToObjMapper(dict, Others)
                let gPayToken = SessionsType.getPaymentSessionObj(sessionObj.sessionsToken, Gpay)

                let tokenObj = switch gPayToken {
                | OtherTokenOptional(optToken) => optToken
                | _ => Some(SessionsType.defaultToken)
                }

                let gpayobj = switch tokenObj {
                | Some(val) => val
                | _ => SessionsType.defaultToken
                }

                let payRequest = GooglePayType.assign(
                  Dict.make()->JSON.Encode.object,
                  GooglePayType.baseRequest->anyTypeToJson,
                  {
                    "allowedPaymentMethods": gpayobj.allowed_payment_methods->arrayJsonToCamelCase,
                  }->anyTypeToJson,
                )

                try {
                  let transactionInfo = gpayobj.transaction_info->getDictFromJson

                  let onPaymentDataChanged = intermediatePaymentData => {
                    let shippingAddress =
                      intermediatePaymentData
                      ->getDictFromJson
                      ->getDictFromDict("shippingAddress")
                      ->ApplePayTypes.billingContactItemToObjMapper
                    let newShippingAddress =
                      [
                        ("state", shippingAddress.administrativeArea->JSON.Encode.string),
                        ("country", shippingAddress.countryCode->JSON.Encode.string),
                        ("zip", shippingAddress.postalCode->JSON.Encode.string),
                      ]->getJsonFromArrayOfJson

                    let paymentMethodType = "google_pay"->JSON.Encode.string

                    let currentPaymentRequest = [
                      (
                        "newTransactionInfo",
                        [
                          (
                            "countryCode",
                            transactionInfo
                            ->getString("country_code", "")
                            ->JSON.Encode.string,
                          ),
                          (
                            "currencyCode",
                            transactionInfo
                            ->getString("currency_code", "")
                            ->JSON.Encode.string,
                          ),
                          ("totalPriceStatus", "FINAL"->JSON.Encode.string),
                          (
                            "totalPrice",
                            transactionInfo
                            ->getString("total_price", "")
                            ->JSON.Encode.string,
                          ),
                        ]->getJsonFromArrayOfJson,
                      ),
                    ]->getJsonFromArrayOfJson

                    if isTaxCalculationEnabled.contents {
                      TaxCalculation.calculateTax(
                        ~shippingAddress=[("address", newShippingAddress)]->getJsonFromArrayOfJson,
                        ~logger,
                        ~publishableKey,
                        ~clientSecret=clientSecretRef.contents,
                        ~paymentMethodType,
                        ~sdkAuthorization=Some(sdkAuthorizationRef.contents),
                      )->then(resp => {
                        switch resp->TaxCalculation.taxResponseToObjMapper {
                        | Some(taxCalculationResponse) => {
                            let updatePaymentRequest = [
                              (
                                "newTransactionInfo",
                                [
                                  ("countryCode", shippingAddress.countryCode->JSON.Encode.string),
                                  (
                                    "currencyCode",
                                    transactionInfo
                                    ->getString("currency_code", "")
                                    ->JSON.Encode.string,
                                  ),
                                  ("totalPriceStatus", "FINAL"->JSON.Encode.string),
                                  (
                                    "totalPrice",
                                    taxCalculationResponse.net_amount
                                    ->minorUnitToString
                                    ->JSON.Encode.string,
                                  ),
                                ]->getJsonFromArrayOfJson,
                              ),
                            ]->getJsonFromArrayOfJson
                            updatePaymentRequest->resolve
                          }
                        | None => currentPaymentRequest->resolve
                        }
                      })
                    } else {
                      currentPaymentRequest->resolve
                    }
                  }
                  let gpayClientRequest = if componentType->getIsExpressCheckoutComponent {
                    {
                      "environment": publishableKey->String.startsWith("pk_prd_")
                        ? "PRODUCTION"
                        : "TEST",
                      "paymentDataCallbacks": {
                        "onPaymentDataChanged": onPaymentDataChanged,
                      },
                    }->anyTypeToJson
                  } else {
                    {
                      "environment": publishableKey->String.startsWith("pk_prd_")
                        ? "PRODUCTION"
                        : "TEST",
                    }->anyTypeToJson
                  }
                  let gPayClient = try {
                    Some(GooglePayType.google(gpayClientRequest))
                  } catch {
                  | err =>
                    logger.setLogError(
                      ~value=`ERROR DURING LOADING GOOGLE PAY CLIENT - ${err
                        ->formatException
                        ->JSON.stringify}`,
                      ~eventName=GOOGLE_PAY_SCRIPT,
                      ~paymentMethod="GOOGLE_PAY",
                    )
                    let msg = [("isReadyToPay", false->JSON.Encode.bool)]->Dict.fromArray
                    mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
                    None
                  }

                  switch gPayClient {
                  | Some(client) =>
                    try {
                      client.isReadyToPay(payRequest)
                      ->then(res => {
                        let dict = res->getDictFromJson
                        let isReadyToPay = getBool(dict, "result", false)
                        let msg = [("isReadyToPay", isReadyToPay->JSON.Encode.bool)]->Dict.fromArray
                        mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
                        resolve()
                      })
                      ->catch(err => {
                        logger.setLogInfo(
                          ~value=err->anyTypeToJson->JSON.stringify,
                          ~eventName=GOOGLE_PAY_FLOW,
                          ~paymentMethod="GOOGLE_PAY",
                          ~logType=DEBUG,
                        )
                        let msg = [("isReadyToPay", false->JSON.Encode.bool)]->Dict.fromArray
                        mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
                        resolve()
                      })
                      ->ignore
                    } catch {
                    | exn =>
                      logger.setLogInfo(
                        ~value=exn->Identity.anyTypeToJson->JSON.stringify,
                        ~eventName=GOOGLE_PAY_FLOW,
                        ~paymentMethod="GOOGLE_PAY",
                        ~logType=DEBUG,
                      )
                      let msg = [("isReadyToPay", false->JSON.Encode.bool)]->Dict.fromArray
                      mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
                      Promise.resolve()->catch(_ => resolve())->ignore
                    }
                  | None => Promise.resolve()->catch(_ => resolve())->ignore
                  }

                  let handleGooglePayMessages = (event: Types.event) => {
                    let evJson = event.data->anyTypeToJson

                    let gpayClicked =
                      evJson
                      ->getOptionalJsonFromJson("GpayClicked")
                      ->getBoolFromOptionalJson(false)

                    let paymentDataRequest =
                      evJson
                      ->getOptionalJsonFromJson("GpayPaymentDataRequest")
                      ->Option.getOr(JSON.Encode.null)

                    let isSavedMethodsFlow =
                      evJson
                      ->getOptionalJsonFromJson("isSavedMethodsFlow")
                      ->getBoolFromOptionalJson(false)

                    if gpayClicked && paymentDataRequest !== JSON.Encode.null {
                      switch gPayClient {
                      | Some(client) => setTimeout(() => {
                          client.loadPaymentData(paymentDataRequest)
                          ->then(
                            json => {
                              let msg =
                                [
                                  ("gpayResponse", json->anyTypeToJson),
                                  ("isSavedMethodsFlow", isSavedMethodsFlow->JSON.Encode.bool),
                                ]->Dict.fromArray
                              event.source->Window.postMessage(
                                msg->JSON.Encode.object->JSON.stringify,
                                event.origin,
                              )
                              let value = "Payment Data Filled: New Payment Method"
                              logger.setLogInfo(
                                ~value,
                                ~eventName=PAYMENT_DATA_FILLED,
                                ~paymentMethod="GOOGLE_PAY",
                              )
                              resolve()
                            },
                          )
                          ->catch(
                            err => {
                              logger.setLogInfo(
                                ~value=err->anyTypeToJson->JSON.stringify,
                                ~eventName=GOOGLE_PAY_FLOW,
                                ~paymentMethod="GOOGLE_PAY",
                                ~logType=DEBUG,
                              )

                              // Unwrap the ReScript exn so the iframe can read Google's statusCode.
                              let gpayError = switch err->JsExn.fromException {
                              | Some(jsError) => jsError->anyTypeToJson
                              | None => err->anyTypeToJson
                              }
                              let msg =
                                [
                                  ("gpayError", gpayError),
                                  ("isSavedMethodsFlow", isSavedMethodsFlow->JSON.Encode.bool),
                                ]->Dict.fromArray
                              event.source->Window.postMessage(
                                msg->JSON.Encode.object->JSON.stringify,
                                event.origin,
                              )
                              resolve()
                            },
                          )
                          ->ignore
                        }, 0)->ignore
                      | None =>
                        logger.setLogInfo(
                          ~value="GooglePay client unavailable for loadPaymentData",
                          ~eventName=GOOGLE_PAY_FLOW,
                          ~paymentMethod="GOOGLE_PAY",
                          ~logType=DEBUG,
                        )
                        let msg =
                          [
                            ("gpayError", "GooglePay client unavailable"->JSON.Encode.string),
                          ]->Dict.fromArray
                        event.source->Window.postMessage(
                          msg->JSON.Encode.object->JSON.stringify,
                          event.origin,
                        )
                        Promise.resolve()->then(_ => resolve())->catch(_ => resolve())->ignore
                      }
                    }
                  }
                  addWalletMessageListener(
                    mountedIframeRef,
                    handleGooglePayMessages,
                    "onGooglePayMessages",
                  )
                } catch {
                | err =>
                  logger.setLogError(
                    ~value=`ERROR DURING LOADING GOOGLE PAY SCRIPT - ${err
                      ->formatException
                      ->JSON.stringify}`,
                    ~eventName=GOOGLE_PAY_SCRIPT,
                    ~paymentMethod="GOOGLE_PAY",
                  )
                }
              })
            } else if (
              switch wallets.googlePay {
              | GooglePayConfigString(Never) | GooglePayConfigObj({display: Never}) => true
              | _ => false
              }
            ) {
              logger.setLogInfo(
                ~value="GooglePay is set as never by merchant",
                ~eventName=GOOGLE_PAY_FLOW,
                ~paymentMethod="GOOGLE_PAY",
                ~logType=INFO,
              )
            }
            if (
              componentType->getIsComponentTypeForPaymentElementCreate &&
              samsungPayPresent->Option.isSome &&
              wallets.samsungPay === Auto
            ) {
              WalletScripts.whenReady(SamsungPay, ~logger, () => {
                let dict = json->getDictFromJson
                let sessionObj = SessionsType.itemToObjMapper(dict, SamsungPayObject)
                let samsungPayToken = SessionsType.getPaymentSessionObj(
                  sessionObj.sessionsToken,
                  SamsungPay,
                )
                let tokenObj = switch samsungPayToken {
                | SamsungPayTokenOptional(optToken) => optToken
                | _ => None
                }

                let sessionObject =
                  tokenObj
                  ->Option.flatMap(JSON.Decode.object)
                  ->Option.getOr(Dict.make())

                let allowedBrands =
                  sessionObject
                  ->getStrArray("allowed_brands")
                  ->Array.map(str => str->String.toLowerCase)

                let payRequest = {
                  "version": sessionObject->getString("version", ""),
                  "allowedBrands": allowedBrands,
                  "protocol": sessionObject->getString("protocol", ""),
                  "serviceId": sessionObject->getString("service_id", ""),
                }->anyTypeToJson

                try {
                  let samsungPayClient = SamsungPayType.samsung({
                    environment: "PRODUCTION",
                  })
                  samsungPayClient.isReadyToPay(payRequest)
                  ->then(res => {
                    let dict = res->getDictFromJson
                    let isReadyToPay = dict->getBool("result", false)
                    let msg = [("isSamsungPayReady", isReadyToPay->JSON.Encode.bool)]->Dict.fromArray
                    mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
                    resolve()
                  })
                  ->catch(err => {
                    logger.setLogError(
                      ~value=`SAMSUNG PAY not ready ${err
                        ->formatException
                        ->JSON.stringify}`,
                      ~eventName=SAMSUNG_PAY,
                      ~paymentMethod="SAMSUNG_PAY",
                      ~logType=ERROR,
                    )
                    resolve()
                  })
                  ->ignore

                  let handleSamsungPayMessages = (event: Types.event) => {
                    let evJson = event.data->anyTypeToJson
                    let samsungPayClicked =
                      evJson
                      ->getOptionalJsonFromJson("SamsungPayClicked")
                      ->getBoolFromOptionalJson(false)

                    let paymentDataRequest =
                      evJson
                      ->getOptionalJsonFromJson("SPayPaymentDataRequest")
                      ->Option.getOr(JSON.Encode.null)

                    let isSavedMethodsFlow =
                      evJson
                      ->getOptionalJsonFromJson("isSavedMethodsFlow")
                      ->getBoolFromOptionalJson(false)

                    if samsungPayClicked && paymentDataRequest !== JSON.Encode.null {
                      samsungPayClient.loadPaymentSheet(payRequest, paymentDataRequest)
                      ->then(json => {
                        let msg =
                          [
                            ("samsungPayResponse", json->anyTypeToJson),
                            ("isSavedMethodsFlow", isSavedMethodsFlow->JSON.Encode.bool),
                          ]->Dict.fromArray
                        event.source->Window.postMessage(
                          msg->JSON.Encode.object->JSON.stringify,
                          event.origin,
                        )
                        resolve()
                      })
                      ->catch(err => {
                        logger.setLogError(
                          ~value=`SAMSUNG PAY Initialization fail ${err
                            ->formatException
                            ->JSON.stringify}`,
                          ~eventName=SAMSUNG_PAY,
                          ~paymentMethod="SAMSUNG_PAY",
                          ~logType=ERROR,
                        )
                        event.source->Window.postMessage(
                          [("samsungPayError", err->anyTypeToJson)]
                          ->getJsonFromArrayOfJson
                          ->JSON.stringify,
                          event.origin,
                        )
                        resolve()
                      })
                      ->ignore
                    }
                  }
                  addWalletMessageListener(
                    mountedIframeRef,
                    handleSamsungPayMessages,
                    "onSamsungPayMessages",
                  )
                } catch {
                | err =>
                  logger.setLogError(
                    ~value=`SAMSUNG PAY Not Ready - ${err->formatException->JSON.stringify}`,
                    ~eventName=SAMSUNG_PAY,
                    ~paymentMethod="SAMSUNG_PAY",
                    ~logType=ERROR,
                  )
                  Console.error("Error loading Samsung Pay")
                }
              })
            } else if wallets.samsungPay === Never {
              logger.setLogInfo(
                ~value="SAMSUNG PAY is set as never by merchant",
                ~eventName=SAMSUNG_PAY,
                ~paymentMethod="SAMSUNG_PAY",
                ~logType=INFO,
              )
            }

            let sessionTokens = preloadSDKWithParams->getJsonFromDict("sessionTokens", json)
            let msg = [("sessions", sessionTokens)]->Dict.fromArray
            mountedIframeRef->Window.iframePostMessage(msg, ~targetOrigin=sdkOrigin)
            resolve()
          })
          ->catch(_ => resolve())
        }

        let disableSavedPaymentMethods =
          newOptions
          ->getDictFromJson
          ->getBool("displaySavedPaymentMethods", true) &&
            !(spmComponents->Array.includes(componentType))->not
        forwardPaymentMethodsToIframe(mountedIframeRef, ~disableSavedPaymentMethods)
        ->catch(_ => resolve())
        ->ignore
        forwardSessionTokensToIframe(mountedIframeRef)->catch(_ => resolve())->ignore
        forwardSdkConfigsDataToIframe(mountedIframeRef)->catch(_ => resolve())->ignore
        mountedIframeRef->Window.iframePostMessage(message, ~targetOrigin=sdkOrigin)
      }

      let eventListenerTracker = makeEventListenerTracker(componentType)

      let paymentElement = LoaderPaymentElement.make(
        componentType,
        newOptions,
        setElementIframeRef,
        mountPostMessage,
        ~appearance,
        ~redirectionFlags: JotaiAtomTypes.redirectionFlags,
        ~logger=Some(logger),
        ~confirmPayment,
        ~eventListenerTracker,
        ~onFullscreenCreated,
        ~getClientSecret=() => clientSecretRef.contents,
        ~ownerId=elementsInstanceId,
      )
      savedPaymentElement->Dict.set(componentType, paymentElement)
      paymentElement
    }
    let cardFormRef = ref((None: option<Types.cardForm>))
    let createCardForm = (): Types.cardForm =>
      switch cardFormRef.contents {
      | Some(group) => group
      | None =>
        let group = PaymentsGroup.makeCardForm(
          ~config={
            clientSecret: clientSecretRef.contents,
            sdkAuthorization: sdkAuthorizationRef.contents,
            publishableKey: Some(publishableKey),
            endpoint: Some(endpoint),
            customBackendUrl: Some(customBackendUrl),
            appearance: Some(appearance),
            locale: locale->JSON.Decode.string,
            logger,
          },
        )
        cardFormRef := Some(group)
        group
      }
    let elements = {
      getElement,
      update,
      fetchUpdates,
      create,
      updateIntent,
      createCardForm,
    }
    WidgetRegistry.registerHandle(elements, () => iframeRef->Array.filterMap(Nullable.toOption))
    elements
  } catch {
  | e => {
      Sentry.captureException(e)
      defaultElement
    }
  }
}
