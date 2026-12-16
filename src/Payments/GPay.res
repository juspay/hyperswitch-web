open Utils
open JotaiAtoms

open GooglePayType
open Promise

@react.component
let make = (
  ~sessionObj: option<SessionsType.token>,
  ~thirdPartySessionObj: option<JSON.t>,
  ~walletOptions,
) => {
  let paymentMethod = "wallet"
  let paymentMethodType = "google_pay"
  let isWallet = walletOptions->Array.includes(paymentMethodType)
  let url = RescriptReactRouter.useUrl()
  let componentName = CardUtils.getQueryParamsDictforKey(url.search, "componentName")
  let loggerState = Jotai.useAtomValue(loggerAtom)
  let {iframeId, sdkAuthorization, parentURL} = Jotai.useAtomValue(keys)
  let isSDKHandleClick = Jotai.useAtomValue(isPaymentButtonHandlerProvidedAtom)
  let {publishableKey} = Jotai.useAtomValue(keys)
  let updateSession = Jotai.useAtomValue(updateSession)
  let options = Jotai.useAtomValue(optionAtom)
  let intent = PaymentHelpers.usePaymentIntent(~isOneClickWallet=isWallet, Some(loggerState), Gpay)
  let isManualRetryEnabled = Jotai.useAtomValue(JotaiAtoms.isManualRetryEnabled)
  let sync = PaymentHelpers.usePaymentSync(~isOneClickWallet=isWallet, Some(loggerState), Gpay)
  let gPayReadiness = Jotai.useAtomValue(isGooglePayReady)
  let isGPayReady = gPayReadiness->Option.getOr(false)
  let trustPayScriptStatus = Jotai.useAtomValue(JotaiAtoms.trustPayScriptStatus)
  let setIsShowOrPayUsing = Jotai.useSetAtom(isShowOrPayUsing)
  let status = CommonHooks.useScript("https://pay.google.com/gp/p/js/pay.js")
  let isGooglePayDelayedSessionFlow = ThirdPartyFlowHelpers.useIsGooglePayDelayedSessionFlow()
  let isGooglePaySDKFlow = React.useMemo(() => {
    sessionObj->Option.isSome
  }, [sessionObj])
  let isGooglePayThirdPartyFlow = React.useMemo(() => {
    thirdPartySessionObj->Option.isSome
  }, [sessionObj])
  let paymentMethodListValue = Jotai.useAtomValue(PaymentUtils.paymentMethodListValue)
  let sdkConfigsValue = Jotai.useAtomValue(PaymentUtils.sdkConfigsValue)

  let areOneClickWalletsRendered = Jotai.useSetAtom(JotaiAtoms.areOneClickWalletsRendered)

  let areRequiredFieldsValid = Jotai.useAtomValue(JotaiAtoms.areRequiredFieldsValid)
  let areRequiredFieldsEmpty = Jotai.useAtomValue(JotaiAtoms.areRequiredFieldsEmpty)
  let (requiredFieldsBody, setRequiredFieldsBody) = React.useState(_ => Dict.make())
  let isTestMode = Jotai.useAtomValue(JotaiAtoms.isTestMode)

  UtilityHooks.useHandlePostMessages(
    ~complete=areRequiredFieldsValid,
    ~empty=areRequiredFieldsEmpty,
    ~paymentType=paymentMethodType,
  )
  let emitter = SubscriptionEventHooks.useSubscriptionEventEmitter()
  SubscriptionEventHooks.useEmitFormStatus(
    ~empty=areRequiredFieldsEmpty,
    ~complete=areRequiredFieldsValid,
    ~isOneClickWallet=isWallet,
  )

  let googlePayPaymentMethodType = switch PaymentMethodsRecord.getPaymentMethodTypeFromList(
    ~paymentMethodListValue,
    ~paymentMethod,
    ~paymentMethodType,
  ) {
  | Some(paymentMethodType) => paymentMethodType
  | None => PaymentMethodsRecord.defaultPaymentMethodType
  }

  let paymentExperience = switch googlePayPaymentMethodType.payment_experience[0] {
  | Some(paymentExperience) => paymentExperience.payment_experience_type
  | None => PaymentMethodsRecord.RedirectToURL
  }

  let isInvokeSDKFlow = React.useMemo(() => {
    (isGooglePaySDKFlow || isGooglePayThirdPartyFlow) &&
      paymentExperience == PaymentMethodsRecord.InvokeSDK
  }, [sessionObj])
  let connectors = React.useMemo(() => {
    SdkConfigParser.getEligibleConnectorsFromPaymentMethods(
      sdkConfigsValue.payment_methods,
      paymentMethod,
      paymentMethodType,
    )
  }, [sdkConfigsValue.payment_methods])

  let (requiredFields, _, _, resolutionContext) = DynamicFieldsUtils.useSuperpositionRequiredFields(
    ~paymentMethod,
    ~paymentMethodType,
  )

  DynamicFieldsUtils.useLogDynamicFieldsRendered(
    ~fields=requiredFields,
    ~paymentMethod,
    ~resolutionContext,
  )

  GooglePayHelpers.useHandleGooglePayResponse(
    ~connectors,
    ~intent,
    ~isWallet,
    ~requiredFieldsBody,
    ~requiredFields,
    ~sdkAuthorization,
  )

  let (
    height,
    resolvedButtonColor,
    resolvedButtonType,
    resolvedButtonRadius,
    resolvedButtonBorderType,
    resolvedButtonSizeMode,
    resolvedButtonLocale,
  ) = switch options.wallets.googlePay {
  | GooglePayConfigObj(cfg) =>
    let (_, heightType, _, _, _) = options.wallets.style.height
    let sharedHeight = switch heightType {
    | GooglePay(val) => val
    | _ => 48
    }
    let (_, sharedButtonType, _, _) = options.wallets.style.type_
    let sharedGPayButtonType = switch sharedButtonType {
    | GooglePay(v) => v->getLabel
    | _ => "plain"
    }
    (
      cfg.height->Option.getOr(sharedHeight),
      cfg.buttonColor->Option.getOr(options.wallets.style.theme == Dark ? "black" : "white"),
      cfg.buttonType->Option.getOr(sharedGPayButtonType),
      cfg.buttonRadius->Option.getOr(options.wallets.style.buttonRadius),
      cfg.buttonBorderType,
      cfg.buttonSizeMode->Option.getOr("fill"),
      cfg.buttonLocale,
    )
  | GooglePayConfigString(_) =>
    let (_, buttonType, _, _) = options.wallets.style.type_
    let (_, heightType, _, _, _) = options.wallets.style.height
    let height = switch heightType {
    | GooglePay(val) => val
    | _ => 48
    }
    (
      height,
      options.wallets.style.theme == Dark ? "black" : "white",
      switch buttonType {
      | GooglePay(v) => v->getLabel
      | _ => "plain"
      },
      options.wallets.style.buttonRadius,
      None,
      "fill",
      None,
    )
  }

  let getGooglePaymentsClient = () => {
    google({"environment": GlobalVars.isProd ? "PRODUCTION" : "TEST"}->Identity.anyTypeToJson)
  }

  let syncPayment = () => {
    sync(
      ~confirmParam={
        return_url: options.wallets.walletReturnUrl,
        publishableKey,
      },
      ~handleUserError=true,
    )
  }
  let {country, state, pinCode} = PaymentUtils.useNonPiiAddressData()

  let onGooglePaymentButtonClicked = () => {
    LoggerUtils.logConfirmTriggered(~logger=loggerState, ~source=Wallet, ~paymentMethodType)
    if isTestMode {
      Console.warn("Google Pay button clicked in test mode - interaction disabled")
      loggerState.setLogInfo(
        ~value="Google Pay button clicked in test mode - interaction disabled",
        ~eventName=GOOGLE_PAY_FLOW,
        ~paymentMethod="GOOGLE_PAY",
      )
    } else {
      loggerState.setLogInfo(
        ~value="GooglePay Button Clicked",
        ~eventName=GOOGLE_PAY_FLOW,
        ~paymentMethod="GOOGLE_PAY",
      )
      PaymentUtils.emitPaymentMethodInfo(
        ~paymentMethod,
        ~paymentMethodType,
        ~country,
        ~state,
        ~pinCode,
      )
      emitter.emitPaymentMethodStatus(
        ~paymentMethod,
        ~paymentMethodType,
        ~isSavedPaymentMethod=false,
        ~isOneClickWallet=isWallet,
      )
      emitter.emitBillingAddress(~country, ~state, ~postalCode=pinCode)
      makeOneClickHandlerPromise(isSDKHandleClick, ~parentOrigin=parentURL)
      ->then(result => {
        let result = result->JSON.Decode.bool->Option.getOr(false)
        if result {
          if isInvokeSDKFlow {
            if isGooglePayDelayedSessionFlow {
              messageParentWindow([
                ("fullscreen", true->JSON.Encode.bool),
                ("param", "paymentloader"->JSON.Encode.string),
                ("iframeId", iframeId->JSON.Encode.string),
              ])
              let bodyDict = PaymentBody.gPayThirdPartySdkBody(~connectors)
              GooglePayHelpers.processPayment(
                ~body=bodyDict,
                ~isThirdPartyFlow=true,
                ~intent,
                ~options,
                ~publishableKey,
                ~isManualRetryEnabled,
              )
            } else {
              GooglePayHelpers.handleGooglePayClicked(
                ~sessionObj,
                ~componentName,
                ~iframeId,
                ~readOnly=options.readOnly,
              )
            }
          } else {
            let bodyDict = PaymentBody.gpayRedirectBody(~connectors)
            GooglePayHelpers.processPayment(
              ~body=bodyDict,
              ~intent,
              ~options,
              ~publishableKey,
              ~isManualRetryEnabled,
            )
          }
        }
        resolve()
      })
      ->catch(_ => resolve())
      ->ignore
    }
  }

  let buttonStyle = {
    let base = {
      "onClick": onGooglePaymentButtonClicked,
      "buttonType": resolvedButtonType,
      "buttonSizeMode": resolvedButtonSizeMode,
      "buttonColor": resolvedButtonColor,
      "buttonRadius": resolvedButtonRadius,
    }

    let optionalEntries =
      [
        ("buttonBorderType", resolvedButtonBorderType),
        ("buttonLocale", resolvedButtonLocale),
      ]->Array.filterMap(((key, value)) =>
        value->Option.map(value => (key, value->JSON.Encode.string))
      )
    base
    ->Identity.anyTypeToJson
    ->getDictFromJson
    ->Dict.toArray
    ->Array.concat(optionalEntries)
    ->getJsonFromArrayOfJson
  }
  let addGooglePayButton = () => {
    let paymentClient = getGooglePaymentsClient()

    let button = paymentClient.createButton(buttonStyle)
    let gpayWrapper = getElementById(Utils.document, "google-pay-button")
    gpayWrapper.innerHTML = ""
    gpayWrapper.appendChild(button)
  }
  React.useEffect(() => {
    if (
      status == "ready" &&
      (isGPayReady ||
      isGooglePayDelayedSessionFlow && trustPayScriptStatus === Loaded ||
      paymentExperience == PaymentMethodsRecord.RedirectToURL) &&
      isWallet
    ) {
      setIsShowOrPayUsing(_ => true)
      addGooglePayButton()
    }
    None
  }, (
    status,
    paymentMethodListValue,
    sessionObj,
    thirdPartySessionObj,
    isGPayReady,
    trustPayScriptStatus,
    isGooglePayDelayedSessionFlow,
  ))

  React.useEffect(() => {
    let handleGooglePayMessages = (ev: Window.event) => {
      let json = ev.data->safeParse
      let dict = json->getDictFromJson
      try {
        if (
          Utils.isParentMessage(~parentOrigin=parentURL, ev) &&
          dict->Dict.get("googlePaySyncPayment")->Option.isSome
        ) {
          syncPayment()
        }
      } catch {
      | _ =>
        loggerState.setLogError(
          ~value="Error in syncing GooglePay Payment",
          ~eventName=GOOGLE_PAY_FLOW,
          // ~internalMetadata=err->formatException->JSON.stringify,
          ~paymentMethod="GOOGLE_PAY",
        )
      }
    }
    Window.addEventListener("message", handleGooglePayMessages)
    Some(
      () => {
        Window.removeEventListener("message", handleGooglePayMessages)
      },
    )
  }, [parentURL])

  let isRenderGooglePayButton =
    (isGPayReady ||
    paymentExperience == PaymentMethodsRecord.RedirectToURL ||
    (isGooglePayDelayedSessionFlow && trustPayScriptStatus === Loaded)) && isWallet

  let shouldShowWalletShimmer = isGooglePayDelayedSessionFlow && trustPayScriptStatus === Loading

  // The loader only checks availability when Google Pay is set to auto.
  let isGooglePayEnabled = switch options.wallets.googlePay {
  | PaymentType.GooglePayConfigString(Auto) | GooglePayConfigObj({display: Auto}) => true
  | _ => false
  }
  let isAvailabilityPending =
    isGooglePayEnabled &&
    isGooglePaySDKFlow &&
    !isGooglePayDelayedSessionFlow &&
    paymentExperience != PaymentMethodsRecord.RedirectToURL &&
    gPayReadiness->Option.isNone
  let isButtonPending = isRenderGooglePayButton && status == "loading"
  ReadyHooks.usePendingWhile(
    ~timeoutMs=ReadyHooks.walletDecisionTimeoutMs,
    isWallet && (isAvailabilityPending || isButtonPending),
  )

  React.useEffect(() => {
    areOneClickWalletsRendered(prev => {
      ...prev,
      isGooglePay: isRenderGooglePayButton,
    })
    None
  }, [isRenderGooglePayButton])

  let submitCallback = GooglePayHelpers.useSubmitCallback(~isWallet, ~sessionObj, ~componentName)
  PaymentMessageHooks.useSubmitPaymentData(submitCallback)

  let buttonClipHeightClass = resolvedButtonSizeMode == "fill" ? "h-full" : ""

  if isWallet {
    <>
      <RenderIf condition={shouldShowWalletShimmer}>
        <WalletShimmer />
      </RenderIf>
      <RenderIf condition={isRenderGooglePayButton}>
        <div
          style={
            height: `${height->Int.toString}px`,
            pointerEvents: updateSession ? "none" : "auto",
            opacity: updateSession ? "0.5" : "1.0",
          }
          className="w-full"
        >
          <div
            style={borderRadius: `${resolvedButtonRadius->Int.toString}px`}
            className={`flex justify-center overflow-hidden ${buttonClipHeightClass}`}
          >
            <div
              id="google-pay-button"
              className="flex justify-center shrink-0 w-max min-w-full h-full"
            />
          </div>
        </div>
      </RenderIf>
    </>
  } else {
    <>
      <DynamicFields paymentMethod paymentMethodType setRequiredFieldsBody />
      <Terms paymentMethod paymentMethodType />
    </>
  }
}

let default = make
