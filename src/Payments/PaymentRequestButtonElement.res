type wallet =
  | GPayWallet
  | PaypalWallet
  | ApplePayWallet
  | KlarnaWallet
  | SamsungPayWallet
  | PazeWallet
  | AmazonPayWallet
  | NONE
let paymentMode = str => {
  switch str {
  | "gpay"
  | "google_pay" =>
    GPayWallet
  | "paypal" => PaypalWallet
  | "applepay"
  | "apple_pay" =>
    ApplePayWallet
  | "samsungpay"
  | "samsung_pay" =>
    SamsungPayWallet
  | "klarna" => KlarnaWallet
  | "paze" => PazeWallet
  | "amazon_pay" => AmazonPayWallet
  | _ => NONE
  }
}

module WalletsSaveDetailsText = {
  @react.component
  let make = () => {
    open JotaiAtoms
    let {isGooglePay, isApplePay, isPaypal, isSamsungPay} = Jotai.useAtomValue(
      areOneClickWalletsRendered,
    )
    let {localeString} = Jotai.useAtomValue(configAtom)
    let isGuestCustomer = UtilityHooks.useIsGuestCustomer()
    let paymentMethodListValue = Jotai.useAtomValue(PaymentUtils.paymentMethodListValue)
    let {alwaysSendCustomerAcceptance} = Jotai.useAtomValue(optionAtom)
    let walletMessageConfig = CustomPaymentMethodsConfig.useCustomPaymentMethodConfigs(
      ~paymentMethod="wallet",
    )

    let shouldRender =
      PaymentUtils.isAppendingCustomerAcceptance(
        ~isGuestCustomer,
        ~paymentType=paymentMethodListValue.payment_type,
        ~alwaysSend=alwaysSendCustomerAcceptance,
      ) &&
      (isGooglePay || isApplePay || isPaypal || isSamsungPay) &&
      walletMessageConfig.displayMode !== Hidden

    <RenderIf condition={shouldRender}>
      {switch walletMessageConfig.displayMode {
      | CustomMessage =>
        let msg = walletMessageConfig.value->Option.getOr("")->String.trim
        <RenderIf condition={msg->String.length > 0}>
          <div className="SaveWalletDetailsLabel text-xs mt-2 text-left text-gray-400">
            <em> {msg->React.string} </em>
          </div>
        </RenderIf>
      | _ =>
        <div
          className="SaveWalletDetailsLabel flex items-center text-xs mt-2 text-left text-gray-400">
          <Icon name="lock" size=10 className="mr-1" />
          <em> {localeString.saveWalletDetails->React.string} </em>
        </div>
      }}
    </RenderIf>
  }
}

@react.component
let make = (~sessions, ~walletOptions) => {
  open SessionsType
  open PayPalHelpers
  let dict = sessions->Utils.getDictFromJson
  let paymentMethodListValue = Jotai.useAtomValue(PaymentUtils.paymentMethodListValue)

  let sessionObj = React.useMemo(() => itemToObjMapper(dict, Others), [dict])

  let trustPayScriptStatus = Jotai.useAtomValue(JotaiAtoms.trustPayScriptStatus)
  let isApplePayReady = Jotai.useAtomValue(JotaiAtoms.isApplePayReady)->Option.getOr(false)

  let isApplePayDelayedSessionFlow = ThirdPartyFlowHelpers.useIsApplePayDelayedSessionFlow()
  let isGooglePayDelayedSessionFlow = ThirdPartyFlowHelpers.useIsGooglePayDelayedSessionFlow()
  let setIsShowOrPayUsingWhileLoading = Jotai.useSetAtom(JotaiAtoms.isShowOrPayUsingWhileLoading)

  let {paypalToken, isPaypalSDKFlow, isPaypalRedirectFlow} = usePaymentMethodData(
    ~paymentMethodListValue,
    ~sessionObj,
  )

  let gPayToken = getPaymentSessionObj(sessionObj.sessionsToken, Gpay)
  let applePaySessionObj = itemToObjMapper(dict, ApplePayObject)
  let applePayToken = getPaymentSessionObj(applePaySessionObj.sessionsToken, ApplePay)

  let samsungPaySessionObj = itemToObjMapper(dict, SamsungPayObject)
  let samsungPayToken = getPaymentSessionObj(samsungPaySessionObj.sessionsToken, SamsungPay)

  let amazonPaySessionObj = itemToObjMapper(dict, AmazonPayObject)
  let amazonPayToken = getPaymentSessionObj(amazonPaySessionObj.sessionsToken, AmazonPay)

  let googlePayThirdPartySessionObj = itemToObjMapper(dict, GooglePayThirdPartyObject)
  let googlePayThirdPartyToken = getPaymentSessionObj(
    googlePayThirdPartySessionObj.sessionsToken,
    Gpay,
  )

  React.useEffect(() => {
    let isTrustPayScriptLoading = trustPayScriptStatus === Loading
    let isApplePayThirdPartyLoading =
      isApplePayDelayedSessionFlow && isApplePayReady && isTrustPayScriptLoading

    let isGooglePayThirdPartyLoading = isGooglePayDelayedSessionFlow && isTrustPayScriptLoading
    if isGooglePayThirdPartyLoading || isApplePayThirdPartyLoading {
      setIsShowOrPayUsingWhileLoading(_ => true)
    } else {
      setIsShowOrPayUsingWhileLoading(_ => false)
    }
    None
  }, (
    isGooglePayDelayedSessionFlow,
    isApplePayDelayedSessionFlow,
    isApplePayReady,
    trustPayScriptStatus,
  ))

  let {isKlarnaSDKFlow, isKlarnaCheckoutFlow} = KlarnaHelpers.usePaymentMethodExperience(
    ~paymentMethodListValue,
    ~sessionObj,
  )

  let klarnaTokenObj = getPaymentSessionObj(sessionObj.sessionsToken, Klarna)
  let pazeTokenObj = getPaymentSessionObj(sessionObj.sessionsToken, Paze)

  let {clientSecret} = Jotai.useAtomValue(JotaiAtoms.keys)
  let options = Jotai.useAtomValue(JotaiAtoms.optionAtom)
  let isTestMode = Jotai.useAtomValue(JotaiAtoms.isTestMode)

  let paymentType = PaymentTypeContext.usePaymentType()
  let {isGooglePay, isApplePay, isPaypal, isKlarna, isSamsungPay, isPaze} = Jotai.useAtomValue(
    JotaiAtoms.areOneClickWalletsRendered,
  )
  ReadyHooks.useLogElementRendered(
    ~paymentType,
    ~isRendered=paymentType->Utils.checkIsWalletElement &&
      (isGooglePay || isApplePay || isPaypal || isKlarna || isSamsungPay || isPaze),
  )

  <div role="region" ariaLabel="Wallet Section" className="flex flex-col gap-2 h-auto w-full">
    {walletOptions
    ->Array.mapWithIndex((item, i) => {
      <ErrorBoundary
        level={ErrorBoundary.RequestButton}
        key={`${item}-${i->Int.toString}-request-button`}
        componentName="PaymentRequestButtonElement">
        <ReusableReactSuspense
          loaderComponent={<WalletShimmer />}
          componentName="PaymentRequestButtonElement"
          key={i->Int.toString}>
          <RenderIf condition={clientSecret->Option.isSome || isTestMode}>
            {switch item->paymentMode {
            | GPayWallet =>
              <SessionPaymentWrapper type_={Wallet}>
                {switch gPayToken {
                | OtherTokenOptional(optToken) =>
                  switch googlePayThirdPartyToken {
                  | GooglePayThirdPartyTokenOptional(googlePayThirdPartyOptToken) =>
                    <GPayLazy
                      sessionObj=optToken
                      thirdPartySessionObj=googlePayThirdPartyOptToken
                      walletOptions
                    />
                  | _ => <GPayLazy sessionObj=optToken thirdPartySessionObj=None walletOptions />
                  }
                | _ => React.null
                }}
              </SessionPaymentWrapper>
            | PaypalWallet =>
              <SessionPaymentWrapper type_={Wallet}>
                {switch paypalToken {
                | OtherTokenOptional(optToken) =>
                  switch (optToken, isPaypalSDKFlow, isPaypalRedirectFlow) {
                  | (Some(token), true, _) => <PaypalSDKLazy sessionObj=token />
                  | (_, _, true) => <PayPalLazy walletOptions />
                  | _ => React.null
                  }
                | _ =>
                  <RenderIf condition={isPaypalRedirectFlow}>
                    <PayPalLazy walletOptions />
                  </RenderIf>
                }}
              </SessionPaymentWrapper>
            | ApplePayWallet =>
              switch applePayToken {
              | ApplePayTokenOptional(optToken) =>
                <ApplePayLazy sessionObj=optToken walletOptions />
              | _ => React.null
              }
            | SamsungPayWallet =>
              switch samsungPayToken {
              | SamsungPayTokenOptional(optToken) =>
                <SamsungPayComponent sessionObj=optToken walletOptions />
              | _ => React.null
              }
            | AmazonPayWallet =>
              switch amazonPayToken {
              | AmazonPayTokenOptional(optToken) =>
                switch optToken {
                | Some(token) => <AmazonPayLazy amazonPayToken={token->Utils.getDictFromJson} />
                | None => React.null
                }
              | _ => React.null
              }
            | KlarnaWallet =>
              <SessionPaymentWrapper type_={Others}>
                {switch klarnaTokenObj {
                | OtherTokenOptional(optToken) =>
                  switch (optToken, isKlarnaSDKFlow, isKlarnaCheckoutFlow) {
                  | (Some(token), true, _) => <KlarnaSDKLazy sessionObj=token />
                  | (_, _, true) => <KlarnaCheckoutLazy />
                  | _ => React.null
                  }
                | _ => React.null
                }}
              </SessionPaymentWrapper>

            | PazeWallet =>
              <RenderIf condition={options.wallets.paze === Auto}>
                <SessionPaymentWrapper type_={Wallet}>
                  {switch pazeTokenObj {
                  | OtherTokenOptional(optToken) =>
                    switch optToken {
                    | Some(token) => <PazeButton token />
                    | None => React.null
                    }
                  | _ => React.null
                  }}
                </SessionPaymentWrapper>
              </RenderIf>
            | NONE => React.null
            }}
          </RenderIf>
        </ReusableReactSuspense>
      </ErrorBoundary>
    })
    ->React.array}
    <Surcharge paymentMethod="wallet" paymentMethodType="google_pay" isForWallets=true />
    <WalletsSaveDetailsText />
  </div>
}
