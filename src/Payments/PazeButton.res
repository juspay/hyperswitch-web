@react.component
let make = (~token: SessionsType.token) => {
  open Utils
  open JotaiAtoms

  let url = RescriptReactRouter.useUrl()
  let componentName = CardUtils.getQueryParamsDictforKey(url.search, "componentName")

  let {iframeId, publishableKey, clientSecret, sdkAuthorization, parentURL} = Jotai.useAtomValue(
    keys,
  )
  let {themeObj} = Jotai.useAtomValue(configAtom)
  let updateSession = Jotai.useAtomValue(updateSession)
  let options = Jotai.useAtomValue(optionAtom)
  let emitter = SubscriptionEventHooks.useSubscriptionEventEmitter()
  let setIsShowOrPayUsing = Jotai.useSetAtom(isShowOrPayUsing)
  let setAreOneClickWalletsRendered = Jotai.useSetAtom(areOneClickWalletsRendered)
  let loggerState = Jotai.useAtomValue(loggerAtom)
  let isManualRetryEnabled = Jotai.useAtomValue(isManualRetryEnabled)
  let intent = PaymentHelpers.usePaymentIntent(~isOneClickWallet=true, Some(loggerState), Paze)
  let paymentIntentId = Utils.getPaymentIdOrExtractFromSdkAuth(
    ~clientSecret=clientSecret->Option.getOr(""),
    ~sdkAuthorization=sdkAuthorization->Utils.getNonEmptyOption,
  )
  let (showLoader, setShowLoader) = React.useState(() => false)
  let isTestMode = Jotai.useAtomValue(JotaiAtoms.isTestMode)
  let {country, state, pinCode} = PaymentUtils.useNonPiiAddressData()

  React.useEffect0(() => {
    setAreOneClickWalletsRendered(prev => {
      ...prev,
      isPaze: true,
    })
    None
  })

  let onClick = _ => {
    LoggerUtils.logConfirmTriggered(
      ~logger=loggerState,
      ~source=Wallet,
      ~paymentMethodType="paze",
    )
    if isTestMode {
      Console.warn("Paze button clicked in test mode - interaction disabled")
      loggerState.setLogInfo(
        ~value="Paze button clicked in test mode - interaction disabled",
        ~eventName=PAZE_SDK_FLOW,
        ~paymentMethod="PAZE",
      )
    } else {
      loggerState.setLogInfo(
        ~value="Paze SDK Button Clicked",
        ~eventName=PAZE_SDK_FLOW,
        ~paymentMethod="PAZE",
      )
      PaymentUtils.emitPaymentMethodInfo(
        ~paymentMethod="wallet",
        ~paymentMethodType="paze",
        ~country,
        ~state,
        ~pinCode,
      )
      emitter.emitPaymentMethodStatus(
        ~paymentMethod="wallet",
        ~paymentMethodType="paze",
        ~isSavedPaymentMethod=false,
        ~isOneClickWallet=true,
      )
      emitter.emitBillingAddress(~country, ~state, ~postalCode=pinCode)
      setShowLoader(_ => true)
      let metadata =
        [
          ("componentName", componentName->JSON.Encode.string),
          ("wallet", (token.walletName :> string)->JSON.Encode.string),
          ("clientId", token.clientId->JSON.Encode.string),
          ("clientName", token.clientName->JSON.Encode.string),
          ("clientProfileId", token.clientProfileId->JSON.Encode.string),
          ("sessionId", paymentIntentId->JSON.Encode.string),
          ("publishableKey", publishableKey->JSON.Encode.string),
          ("sdkAuthorization", sdkAuthorization->Option.getOr("")->JSON.Encode.string),
          ("emailAddress", token.email_address->JSON.Encode.string),
          ("transactionAmount", token.transaction_amount->JSON.Encode.string),
          ("transactionCurrencyCode", token.transaction_currency_code->JSON.Encode.string),
        ]->getJsonFromArrayOfJson

      messageParentWindow([
        ("fullscreen", true->JSON.Encode.bool),
        ("param", "pazeWallet"->JSON.Encode.string),
        ("iframeId", iframeId->JSON.Encode.string),
        ("metadata", metadata),
      ])
    }
  }

  React.useEffect(() => {
    let handlePazeCallback = (ev: Window.event) => {
      let json = ev.data->safeParse
      let dict = json->Utils.getDictFromJson->getDictFromDict("data")
      if Utils.isParentMessage(~parentOrigin=parentURL, ev) && dict->getBool("isPaze", false) {
        setShowLoader(_ => false)
        messageParentWindow([
          ("fullscreen", true->JSON.Encode.bool),
          ("param", "paymentloader"->JSON.Encode.string),
          ("iframeId", iframeId->JSON.Encode.string),
        ])
        if dict->getOptionString("completeResponse")->Option.isSome {
          let completeResponse = dict->getString("completeResponse", "")
          intent(
            ~bodyArr=PaymentBody.pazeBody(~completeResponse),
            ~confirmParam={
              return_url: options.wallets.walletReturnUrl,
              publishableKey,
            },
            ~handleUserError=false,
            ~manualRetry=isManualRetryEnabled,
          )
        }
      }
    }

    setIsShowOrPayUsing(_ => true)
    Window.addEventListener("message", handlePazeCallback)
    Some(() => Window.removeEventListener("message", handlePazeCallback))
  }, (sdkAuthorization, parentURL))
  <button
    disabled={showLoader}
    onClick
    className="w-full flex flex-row justify-center items-center"
    style={
      borderRadius: themeObj.buttonBorderRadius,
      backgroundColor: "#2B63FF",
      height: themeObj.buttonHeight,
      cursor: {showLoader ? "not-allowed" : "pointer"},
      width: themeObj.buttonWidth,
      border: `${themeObj.buttonBorderWidth} solid ${themeObj.buttonBorderColor}`,
      pointerEvents: updateSession ? "none" : "auto",
      opacity: showLoader || updateSession ? "0.5" : "1.0",
    }>
    {showLoader ? <Spinner /> : <Icon name="paze" size=55 />}
  </button>
}
