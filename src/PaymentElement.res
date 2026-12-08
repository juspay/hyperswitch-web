open PaymentType
open Utils
open PaymentUtils

let cardsToRender = (width: int) => {
  let minWidth = 130
  let noOfCards = (width - 40) / minWidth
  noOfCards
}

@react.component
let make = (~cardProps, ~expiryProps, ~cvcProps, ~paymentType: CardThemeType.mode) => {
  let divRef = React.useRef(Nullable.null)

  let {
    paymentMethodOrder,
    allowedPaymentMethods,
    layout,
    customerPaymentMethods,
    displaySavedPaymentMethods,
    sdkHandleConfirmPayment,
  } = Jotai.useAtomValue(JotaiAtoms.optionAtom)
  let showDefaultCard = shouldShowDefaultCard(~paymentMethodOrder, ~allowedPaymentMethods)
  let {localeString} = Jotai.useAtomValue(JotaiAtoms.configAtom)
  let optionAtomValue = Jotai.useAtomValue(JotaiAtoms.optionAtom)
  let paymentMethodList = Jotai.useAtomValue(JotaiAtoms.paymentMethodList)
  let applePayReadiness = Jotai.useAtomValue(JotaiAtoms.isApplePayReady)
  let gPayReadiness = Jotai.useAtomValue(JotaiAtoms.isGooglePayReady)
  let isApplePayReady = applePayReadiness->Option.getOr(false)
  let isGPayReady = gPayReadiness->Option.getOr(false)
  let isVgsScriptReady = Jotai.useAtomValue(JotaiAtoms.isVgsScriptReady)
  let loggerState = Jotai.useAtomValue(JotaiAtoms.loggerAtom)
  let isShowOrPayUsing = Jotai.useAtomValue(JotaiAtoms.isShowOrPayUsing)
  let isShowOrPayUsingWhileLoading = Jotai.useAtomValue(JotaiAtoms.isShowOrPayUsingWhileLoading)
  let setIsTokenize = Jotai.useSetAtom(JotaiAtoms.isTokenize)
  let sdkConfigsValue = Jotai.useAtomValue(PaymentUtils.sdkConfigsValue)
  let {publishableKey, iframeId} = Jotai.useAtomValue(JotaiAtoms.keys)
  let sessionToken = Jotai.useAtomValue(JotaiAtoms.sessions)

  let clickToPayConfig = Jotai.useAtomValue(JotaiAtoms.clickToPayConfig)
  let (selectedOption, setSelectedOption) = Jotai.useAtom(JotaiAtoms.selectedOptionAtom)
  let (showPaymentMethodsScreen, setShowPaymentMethodsScreen) = Jotai.useAtom(
    JotaiAtoms.showPaymentMethodsScreen,
  )
  let (paymentToken, setPaymentToken) = Jotai.useAtom(JotaiAtoms.paymentTokenAtom)
  let (paymentMethodListValue, setPaymentMethodListValue) = Jotai.useAtom(paymentMethodListValue)

  let (sessions, setSessions) = React.useState(_ => Dict.make()->JSON.Encode.object)
  let (paymentOptions, setPaymentOptions) = React.useState(_ => [])
  let (walletOptions, setWalletOptions) = React.useState(_ => [])
  let (cardsContainerWidth, setCardsContainerWidth) = React.useState(_ => 0)
  let (dropDownOptions: array<string>, setDropDownOptions) = React.useState(_ => [])
  let (cardOptions: array<string>, setCardOptions) = React.useState(_ => [])
  let (savedMethods, setSavedMethods) = React.useState(_ => [])
  let (
    loadSavedCards: savedCardsLoadState,
    setLoadSavedCards: (savedCardsLoadState => savedCardsLoadState) => unit,
  ) = React.useState(_ => LoadingSavedCards)
  let (isClickToPayAuthenticateError, setIsClickToPayAuthenticateError) = React.useState(_ => false)
  let (areClickToPayUIScriptsLoaded, setAreClickToPayUIScriptsLoaded) = React.useState(_ => false)

  let isShowPaymentMethodsDependingOnClickToPay = React.useMemo(() => {
    PaymentUtils.canShowClickToPay(~allowedPaymentMethods, ~paymentMethodListValue) &&
    (clickToPayConfig.clickToPayCards->Option.getOr([])->Array.length > 0 ||
    clickToPayConfig.isReady->Option.getOr(false) &&
      clickToPayConfig.clickToPayCards->Option.isNone ||
    clickToPayConfig.email !== "") && !isClickToPayAuthenticateError
  }, (clickToPayConfig, isClickToPayAuthenticateError, allowedPaymentMethods, paymentMethodListValue))

  let layoutClass = CardUtils.getLayoutClass(layout)
  let {
    displayInSeparateScreen,
    groupByPaymentMethods,
  } = layoutClass.savedMethodCustomization.groupingBehavior
  let groupSavedMethodsWithPaymentMethods = !displayInSeparateScreen && groupByPaymentMethods

  let groupSavedMethodsSeparately = !displayInSeparateScreen && !groupByPaymentMethods

  let (getVisaCards, closeComponentIfSavedMethodsAreEmpty) = ClickToPayHook.useClickToPay(
    ~areClickToPayUIScriptsLoaded,
    ~setSessions,
    ~setAreClickToPayUIScriptsLoaded,
    ~savedMethods,
    ~loadSavedCards,
  )

  React.useEffect(() => {
    switch (displaySavedPaymentMethods, customerPaymentMethods) {
    | (false, _) => {
        setShowPaymentMethodsScreen(_ => isShowPaymentMethodsDependingOnClickToPay->not)
        setLoadSavedCards(_ => LoadedSavedCards([], true))
      }
    | (_, LoadingSavedCards) => ()
    | (_, LoadedSavedCards(savedPaymentMethods, isGuestCustomer)) => {
        let displayDefaultSavedPaymentIcon = optionAtomValue.displayDefaultSavedPaymentIcon
        let sortSavedPaymentMethods = (a, b) => {
          let defaultCompareVal = compareLogic(
            Date.fromString(a.lastUsedAt),
            Date.fromString(b.lastUsedAt),
          )
          if displayDefaultSavedPaymentIcon {
            if a.defaultPaymentMethodSet {
              -1.
            } else if b.defaultPaymentMethodSet {
              1.
            } else {
              defaultCompareVal
            }
          } else {
            defaultCompareVal
          }
        }

        let finalSavedPaymentMethods =
          savedPaymentMethods
          ->filterSavedMethodsByAllowlist(~allowedPaymentMethods)
          ->Array.copy
          ->filterSavedMethodsByHiddenList(
            ~hiddenPaymentMethods=layoutClass.savedMethodCustomization.hiddenPaymentMethods,
          )
          ->filterSavedMethodsByWalletReadiness(~isApplePayReady, ~isGooglePayReady=isGPayReady)
        finalSavedPaymentMethods->Array.sort(sortSavedPaymentMethods)

        let paymentOrder = paymentMethodOrder->getOptionalArr->removeDuplicate

        let sortSavedMethodsBasedOnPriority =
          finalSavedPaymentMethods->sortCustomerMethodsBasedOnPriority(
            paymentOrder,
            ~displayDefaultSavedPaymentIcon,
          )

        setSavedMethods(_ => sortSavedMethodsBasedOnPriority)
        setLoadSavedCards(_ =>
          finalSavedPaymentMethods->Array.length == 0
            ? NoResult(isGuestCustomer)
            : LoadedSavedCards(finalSavedPaymentMethods, isGuestCustomer)
        )
        setShowPaymentMethodsScreen(_ =>
          finalSavedPaymentMethods->Array.length == 0 &&
            isShowPaymentMethodsDependingOnClickToPay->not
        )
      }
    | (_, NoResult(isGuestCustomer)) => {
        setLoadSavedCards(_ => NoResult(isGuestCustomer))
        setShowPaymentMethodsScreen(_ => isShowPaymentMethodsDependingOnClickToPay->not)
      }
    }

    None
  }, (
    customerPaymentMethods,
    displaySavedPaymentMethods,
    optionAtomValue,
    isApplePayReady,
    isGPayReady,
    clickToPayConfig.isReady,
    isShowPaymentMethodsDependingOnClickToPay,
    layoutClass.savedMethodCustomization.hiddenPaymentMethods,
  ))

  React.useEffect(() => {
    let defaultSelectedPaymentMethod = optionAtomValue.displayDefaultSavedPaymentIcon
      ? savedMethods->Array.find(savedMethod => savedMethod.defaultPaymentMethodSet)
      : savedMethods->Array.get(0)

    let isSavedMethodsEmpty = savedMethods->Array.length === 0

    let tokenObj = switch (isSavedMethodsEmpty, defaultSelectedPaymentMethod) {
    | (false, Some(defaultSelectedPaymentMethod)) => Some(defaultSelectedPaymentMethod)
    | (false, None) => Some(savedMethods->Array.get(0)->Option.getOr(defaultCustomerMethods))
    | _ => None
    }

    switch tokenObj {
    | Some(obj) =>
      setPaymentToken(_ => {
        paymentToken: obj.paymentToken,
        customerId: obj.customerId,
      })
    | None => ()
    }
    None
  }, [savedMethods])

  // Resolve the collection mode from the loaded config on the first render.
  // Keeping this behind an effect briefly mounted the raw collector before
  // remounting the tokenising collector for vault-enabled accounts.
  let isTokenize = switch sdkConfigsValue.account_config {
  | Some(val) =>
    switch val.profile {
    | Some(vault) => vault.vaulting_action === Tokenize
    | None => false
    }
  | None => false
  }

  React.useEffect(() => {
    setIsTokenize(_ => isTokenize)
    None
  }, [isTokenize])

  // `vaulting_action=tokenize` expresses the account preference, while the
  // sessions response is the source of truth that a usable vault is actually
  // available for this payment. Falling into Tokenise + NoVault keeps the card
  // number inside the inner iframe, where the outer payment-method-list
  // eligibility configuration is unavailable. Route that case through RawEmit
  // so eligibility stays in the outer iframe, matching the pre-unification
  // pre-unification no-vault card flow.
  let hasVaultCredentials = React.useMemo(() => {
    switch VaultHelpers.getVaultCredentialsFromSessions(sessionToken) {
    | HyperswitchVault(credentials) =>
      credentials.sdkAuthorization !== "" && credentials.pmSessionId !== ""
    | VGS(credentials) => credentials.vaultId !== "" && credentials.environment !== ""
    | NoVault => false
    }
  }, [sessionToken])
  // While a tokenising account's sessions payload is in flight, retain the old
  // tokenising collector experience. Only fall back to raw after sessions have
  // resolved and confirmed that no usable vault exists; this also guarantees
  // PAN forwarding is never enabled before vault resolution.
  let cardCollectionMode = if !isTokenize {
    "raw"
  } else {
    switch sessionToken {
    | Loading => "tokenise"
    | _ => hasVaultCredentials ? "tokenise" : "raw"
    }
  }

  let areAllApplePayRequiredFieldsPrefilled = DynamicFieldsUtils.useAreWalletRequiredFieldsPrefilled(
    ~paymentMethodType="apple_pay",
  )
  let areAllGooglePayRequiredFieldsPrefilled = DynamicFieldsUtils.useAreWalletRequiredFieldsPrefilled(
    ~paymentMethodType="google_pay",
  )
  let areAllPaypalRequiredFieldsPrefilled = DynamicFieldsUtils.useAreWalletRequiredFieldsPrefilled(
    ~paymentMethodType="paypal",
  )
  let (walletList, paymentOptionsList, actualList) = useGetPaymentMethodList(
    ~paymentType,
    ~sessions,
    ~areAllApplePayRequiredFieldsPrefilled,
    ~areAllGooglePayRequiredFieldsPrefilled,
    ~areAllPaypalRequiredFieldsPrefilled,
  )

  let dict = sessions->getDictFromJson
  let sessionObj = SessionsType.itemToObjMapper(dict, Others)
  let applePaySessionObj = SessionsType.itemToObjMapper(dict, ApplePayObject)
  let applePayToken = SessionsType.getPaymentSessionObj(applePaySessionObj.sessionsToken, ApplePay)
  let gPayToken = SessionsType.getPaymentSessionObj(sessionObj.sessionsToken, Gpay)
  let googlePayThirdPartySessionObj = SessionsType.itemToObjMapper(dict, GooglePayThirdPartyObject)
  let googlePayThirdPartyToken = SessionsType.getPaymentSessionObj(
    googlePayThirdPartySessionObj.sessionsToken,
    Gpay,
  )
  let {paypalToken, isPaypalSDKFlow, isPaypalRedirectFlow} = PayPalHelpers.usePaymentMethodData(
    ~paymentMethodListValue,
    ~sessionObj,
  )
  let showAllPaymentMethods = layoutClass.paymentMethodsArrangementForTabs === Grid

  React.useEffect(() => {
    switch paymentMethodList {
    | Loaded(paymentlist) =>
      let pList = paymentlist->getDictFromJson->PaymentMethodsRecord.itemToObjMapperFromClientList

      setPaymentOptions(_ =>
        [
          ...showDefaultCard ? ["card"] : [],
          ...paymentOptionsList,
        ]->removeDuplicate
      )
      setWalletOptions(_ => walletList)
      setPaymentMethodListValue(_ => pList)

      if !(actualList->Array.includes(selectedOption)) && selectedOption !== "" {
        ErrorUtils.manageErrorWarning(
          SDK_CONNECTOR_WARNING,
          ~dynamicStr="Please enable Card Payment in the dashboard, or 'ShowCard.FormByDefault' to false.",
          ~logger=loggerState,
        )
      } else if !checkPriorityList(paymentMethodOrder) {
        ErrorUtils.manageErrorWarning(
          SDK_CONNECTOR_WARNING,
          ~dynamicStr=`'paymentMethodOrder' is ${Array.join(
              paymentMethodOrder->getOptionalArr,
              ", ",
            )} . Please enable Card Payment as 1st priority to show it as default.`,
          ~logger=loggerState,
        )
      }

    | LoadError(_)
    | SemiLoaded =>
      setPaymentOptions(_ => showDefaultCard ? ["card"] : [])
    | _ => ()
    }
    None
  }, (paymentMethodList, walletList, paymentOptionsList, actualList, allowedPaymentMethods, showDefaultCard))

  React.useEffect(() => {
    if !showAllPaymentMethods {
      if layoutClass.\"type" == Tabs {
        let isCard = cardOptions->Array.includes(selectedOption)
        if !isCard {
          let (cardArr, dropdownArr) = CardUtils.swapCardOption(
            cardOptions,
            dropDownOptions,
            selectedOption,
          )
          setCardOptions(_ => cardArr)
          setDropDownOptions(_ => dropdownArr)
        }
      }
    }
    if selectedOption !== "" {
      loggerState.setLogInfo(
        ~value="",
        ~eventName=PAYMENT_METHOD_CHANGED,
        ~paymentMethod=selectedOption->String.toUpperCase,
      )
    }

    None
  }, (selectedOption, cardOptions, dropDownOptions, showAllPaymentMethods, layoutClass))

  let isSelectedOptionValid = React.useMemo(() => {
    selectedOption !== "" && paymentOptions->Array.includes(selectedOption)
  }, (paymentOptions, selectedOption))

  React.useEffect(() => {
    let cardsCount: int = cardsToRender(cardsContainerWidth)
    let cardOpts = Array.slice(~start=0, ~end=cardsCount, paymentOptions)
    let dropOpts = paymentOptions->Array.sliceToEnd(~start=cardsCount)
    let isCard: bool = cardOpts->Array.includes(selectedOption)
    let shouldSwapSelectedOption = !isCard && isSelectedOptionValid && !showAllPaymentMethods
    if shouldSwapSelectedOption {
      let (cardArr, dropdownArr) = CardUtils.swapCardOption(cardOpts, dropOpts, selectedOption)
      setCardOptions(_ => cardArr)
      setDropDownOptions(_ => dropdownArr)
    } else if showAllPaymentMethods {
      setCardOptions(_ => paymentOptions)
      setDropDownOptions(_ => [])
    } else {
      setCardOptions(_ => cardOpts)
      setDropDownOptions(_ => dropOpts)
    }
    None
  }, (cardsContainerWidth, paymentOptions))
  let cardShimmerCount = React.useMemo(() => {
    cardsToRender(cardsContainerWidth)
  }, [cardsContainerWidth])
  let submitCallback = React.useCallback((ev: Window.event) => {
    let json = ev.data->safeParse
    let confirm = json->getDictFromJson->ConfirmType.itemToObjMapper
    if confirm.doSubmit && selectedOption == "" {
      postFailedSubmitResponse(~errortype="validation_error", ~message="Select a payment method")
    }
  }, [selectedOption])
  PaymentMessageHooks.useSubmitPaymentData(submitCallback)
  React.useEffect(() => {
    let shouldAutoOpenSavedMethods =
      !layoutClass.savedMethodCustomization.defaultCollapsed &&
      groupSavedMethodsSeparately &&
      paymentOptions->Array.includes("saved_methods")
    setSelectedOption(prev => {
      if prev !== "" && paymentOptions->Array.includes(prev) {
        prev
      } else if layoutClass.defaultCollapsed {
        shouldAutoOpenSavedMethods ? "saved_methods" : ""
      } else {
        switch paymentMethodList {
        | SemiLoaded
        | LoadError(_) =>
          showDefaultCard ? "card" : ""
        | Loaded(_) =>
          paymentOptions->Array.includes(selectedOption)
            ? selectedOption
            : paymentOptions->Array.get(0)->Option.getOr("")
        | _ => paymentOptions->Array.get(0)->Option.getOr("")
        }
      }
    })
    None
  }, (
    layoutClass.defaultCollapsed,
    layoutClass.savedMethodCustomization.defaultCollapsed,
    groupSavedMethodsSeparately,
    paymentOptions,
    paymentMethodList,
    selectedOption,
    showDefaultCard,
  ))

  let (cardMounted, setCardMounted) = React.useState(() => false)
  React.useEffect(() => {
    if !cardMounted && selectedOption->PaymentModeType.paymentMode == Card {
      setCardMounted(_ => true)
    }
    None
  }, (cardMounted, selectedOption))

  let isCardAllowed = isRenderedPaymentMethodAllowed(
    ~allowedPaymentMethods,
    ~paymentMethodListValue,
    "card",
  )
  let paymentFormElement = {
    let cardIsActive = selectedOption->PaymentModeType.paymentMode == Card && isCardAllowed
    <>
      <RenderIf condition={cardMounted && isCardAllowed}>
        <div style={display: cardIsActive ? "" : "none"} ariaHidden={!cardIsActive}>
          <ReadyHooks.Ignored isIgnored={!cardIsActive}>
            <ParentCardComponent
              key={`card-${cardCollectionMode}`} cardCollectionMode isActive=cardIsActive
            />
          </ReadyHooks.Ignored>
        </div>
      </RenderIf>
      <ErrorBoundary key={selectedOption} componentName="PaymentElement" publishableKey>
      {switch selectedOption->PaymentModeType.paymentMode {
      | SavedMethods =>
        <SavedMethods
          paymentToken
          setPaymentToken
          savedMethods
          loadSavedCards
          cvcProps
          sessions
          isClickToPayAuthenticateError
          setIsClickToPayAuthenticateError
          getVisaCards
          closeComponentIfSavedMethodsAreEmpty
        />
      | Card => React.null
      | ACHTransfer =>
        <ReusableReactSuspense
          loaderComponent={<LoaderPaymentShimmer />} componentName="ACHBankTransferLazy">
          <ACHBankTransferLazy />
        </ReusableReactSuspense>
      | SepaTransfer =>
        <ReusableReactSuspense
          loaderComponent={<LoaderPaymentShimmer />} componentName="SepaBankTransferLazy">
          <SepaBankTransferLazy />
        </ReusableReactSuspense>
      | InstantTransfer =>
        <ReusableReactSuspense
          loaderComponent={<LoaderPaymentShimmer />} componentName="InstantBankTransferLazy">
          <InstantBankTransferLazy />
        </ReusableReactSuspense>
      | InstantTransferFinland =>
        <ReusableReactSuspense
          loaderComponent={<LoaderPaymentShimmer />} componentName="InstantBankTransferFinlandLazy">
          <InstantBankTransferFinlandLazy />
        </ReusableReactSuspense>
      | InstantTransferPoland =>
        <ReusableReactSuspense
          loaderComponent={<LoaderPaymentShimmer />} componentName="InstantBankTransferPolandLazy">
          <InstantBankTransferPolandLazy />
        </ReusableReactSuspense>
      | BacsTransfer =>
        <ReusableReactSuspense
          loaderComponent={<LoaderPaymentShimmer />} componentName="BacsBankTransferLazy">
          <BacsBankTransferLazy />
        </ReusableReactSuspense>
      | ACHBankDebit =>
        <ReusableReactSuspense
          loaderComponent={<LoaderPaymentShimmer />} componentName="ACHBankDebitLazy">
          <ACHBankDebitLazy />
        </ReusableReactSuspense>
      | SepaBankDebit =>
        <ReusableReactSuspense
          loaderComponent={<LoaderPaymentShimmer />} componentName="SepaBankDebitLazy">
          <SepaBankDebitLazy />
        </ReusableReactSuspense>
      | BacsBankDebit =>
        <ReusableReactSuspense
          loaderComponent={<LoaderPaymentShimmer />} componentName="BacsBankDebitLazy">
          <BacsBankDebitLazy />
        </ReusableReactSuspense>
      | BanContactCard => <ParentCardComponent cardCollectionMode="raw" isBancontact=true />
      | BecsBankDebit =>
        <ReusableReactSuspense
          loaderComponent={<LoaderPaymentShimmer />} componentName="BecsBankDebitLazy">
          <BecsBankDebitLazy />
        </ReusableReactSuspense>
      | Boleto =>
        <ReusableReactSuspense
          loaderComponent={<LoaderPaymentShimmer />} componentName="BoletoLazy">
          <BoletoLazy />
        </ReusableReactSuspense>
      | ApplePay =>
        switch applePayToken {
        | ApplePayTokenOptional(optToken) =>
          <ReusableReactSuspense
            loaderComponent={<LoaderPaymentShimmer />} componentName="ApplePayLazy">
            <ApplePayLazy sessionObj=optToken walletOptions />
          </ReusableReactSuspense>
        | _ => React.null
        }
      | GooglePay =>
        <SessionPaymentWrapper type_={Wallet}>
          {switch gPayToken {
          | OtherTokenOptional(optToken) =>
            <ReusableReactSuspense
              loaderComponent={<LoaderPaymentShimmer />} componentName="GPayLazy">
              {switch googlePayThirdPartyToken {
              | GooglePayThirdPartyTokenOptional(googlePayThirdPartyOptToken) =>
                <GPayLazy
                  sessionObj=optToken thirdPartySessionObj=googlePayThirdPartyOptToken walletOptions
                />
              | _ => <GPayLazy sessionObj=optToken thirdPartySessionObj=None walletOptions />
              }}
            </ReusableReactSuspense>
          | _ => React.null
          }}
        </SessionPaymentWrapper>
      | PayPal =>
        <SessionPaymentWrapper type_={Wallet}>
          {switch paypalToken {
          | OtherTokenOptional(optToken) =>
            switch (optToken, isPaypalSDKFlow, isPaypalRedirectFlow) {
            | (Some(_token), true, _) => {
                loggerState.setLogInfo(
                  ~value="PayPal Invoke SDK Flow in Tabs",
                  ~eventName=PAYPAL_SDK_FLOW,
                )
                React.null
              }
            | (_, _, true) => <PayPalLazy walletOptions />
            | _ => React.null
            }
          | _ =>
            <RenderIf condition={isPaypalRedirectFlow}>
              <PayPalLazy walletOptions />
            </RenderIf>
          }}
        </SessionPaymentWrapper>
      | _ =>
        <ReusableReactSuspense
          loaderComponent={<LoaderPaymentShimmer />} componentName="PaymentMethodsWrapperLazy">
          <PaymentMethodsWrapperLazy paymentMethodName=selectedOption />
        </ReusableReactSuspense>
      }}
      </ErrorBoundary>
    </>
  }

  let checkoutEle = if groupSavedMethodsWithPaymentMethods {
    <SavedMethodsWithPaymentForm
      savedMethods
      setPaymentToken
      cvcProps
      paymentToken
      sessions
      loadSavedCards
      isClickToPayAuthenticateError
      setIsClickToPayAuthenticateError
      getVisaCards
      isShowPaymentMethodsDependingOnClickToPay
      closeComponentIfSavedMethodsAreEmpty>
      {paymentFormElement}
    </SavedMethodsWithPaymentForm>
  } else {
    paymentFormElement
  }

  let paymentLabel = if displaySavedPaymentMethods {
    showPaymentMethodsScreen
      ? optionAtomValue.paymentMethodsHeaderText
      : optionAtomValue.savedPaymentMethodsHeaderText
  } else {
    optionAtomValue.paymentMethodsHeaderText
  }

  React.useEffect(() => {
    if groupSavedMethodsWithPaymentMethods || groupSavedMethodsSeparately {
      setShowPaymentMethodsScreen(_ => true)
    }
    None
  }, (groupSavedMethodsWithPaymentMethods, groupSavedMethodsSeparately))

  let shouldShowSavedMethods =
    displaySavedPaymentMethods || isShowPaymentMethodsDependingOnClickToPay

  let shouldShowSavedMethodsScreen =
    !groupSavedMethodsWithPaymentMethods &&
    !groupSavedMethodsSeparately &&
    !showPaymentMethodsScreen &&
    shouldShowSavedMethods

  let hasSavedPaymentMethods = displaySavedPaymentMethods && savedMethods->Array.length > 0

  let shouldShowUseExistingMethodsButton =
    !groupSavedMethodsWithPaymentMethods &&
    !groupSavedMethodsSeparately &&
    (hasSavedPaymentMethods || isShowPaymentMethodsDependingOnClickToPay) &&
    showPaymentMethodsScreen

  let isLoadingGroupedSavedMethods =
    customerPaymentMethods == LoadingSavedCards &&
      (groupSavedMethodsWithPaymentMethods || groupSavedMethodsSeparately)

  let hasPaymentOrWalletOptions =
    paymentOptions->Array.length > 0 || walletOptions->Array.length > 0

  let shouldDisplayPaymentMethodsScreen =
    groupSavedMethodsWithPaymentMethods || groupSavedMethodsSeparately || showPaymentMethodsScreen

  let isClickToPayPending =
    PaymentUtils.canShowClickToPay(~allowedPaymentMethods, ~paymentMethodListValue) &&
    clickToPayConfig.isReady->Option.isNone
  let shouldShowShimmer = isClickToPayPending || isLoadingGroupedSavedMethods

  let shouldRenderPaymentSection =
    !isLoadingGroupedSavedMethods &&
    hasPaymentOrWalletOptions &&
    shouldDisplayPaymentMethodsScreen &&
    !isClickToPayPending

  let isSavedMethodsScreenShown = !shouldShowShimmer && shouldShowSavedMethodsScreen
  let (reportSavedMethodsPending, isSavedMethodsLoaded) = ReadyHooks.useSection(
    ~isMounted=isSavedMethodsScreenShown,
  )
  let (reportPaymentMethodsPending, isPaymentMethodsLoaded) = ReadyHooks.useSection(
    ~isMounted=shouldRenderPaymentSection,
  )
  let (reportWalletsPending, isWalletsLoaded) = ReadyHooks.useSection(
    ~isMounted=shouldRenderPaymentSection,
  )

  // The sections on screen and whether each has loaded; the saved methods screen and the
  // payment section are never shown together.
  let shownSections =
    [
      (isSavedMethodsScreenShown, isSavedMethodsLoaded),
      (shouldRenderPaymentSection && paymentOptions->Array.length > 0, isPaymentMethodsLoaded),
      (
        shouldRenderPaymentSection && walletOptions->Array.length > 0,
        isWalletsLoaded && sessionToken != Loading,
      ),
    ]->Array.filterMap(((isShown, isLoaded)) => isShown ? Some(isLoaded) : None)
  // A wallet in the list may still be deciding whether it can be shown.
  let hasMethodType = methodType =>
    paymentMethodListValue.payment_methods->Array.some(method =>
      method.payment_method_types->Array.some(type_ =>
        type_.payment_method_type === methodType &&
        PaymentType.isPaymentMethodAllowed(
          allowedPaymentMethods,
          ~paymentMethod=method.payment_method,
          ~paymentMethodType=Some(methodType),
        )
      )
    )
  // The loader only checks Google Pay's availability when it is set to auto.
  let isGooglePayAuto = switch optionAtomValue.wallets.googlePay {
  | PaymentType.GooglePayConfigString(Auto) | GooglePayConfigObj({display: Auto}) => true
  | _ => false
  }
  let isWalletDecisionPending = ReadyHooks.useIsStillPending(
    ~timeoutMs=ReadyHooks.walletDecisionTimeoutMs,
    (hasMethodType("apple_pay") && applePayReadiness->Option.isNone) ||
      (isGooglePayAuto && hasMethodType("google_pay") && gPayReadiness->Option.isNone),
  )
  // Likewise for a saved wallet, which the saved-methods screen only lists once it is available.
  let hasSavedMethodType = methodType =>
    switch customerPaymentMethods {
    | LoadedSavedCards(savedPaymentMethods, _) =>
      savedPaymentMethods
      ->filterSavedMethodsByAllowlist(~allowedPaymentMethods)
      ->filterSavedMethodsByHiddenList(
        ~hiddenPaymentMethods=layoutClass.savedMethodCustomization.hiddenPaymentMethods,
      )
      ->Array.some(savedMethod => savedMethod.paymentMethodType === Some(methodType))
    | _ => false
    }
  let isSavedWalletDecisionPending = ReadyHooks.useIsStillPending(
    ~timeoutMs=ReadyHooks.walletDecisionTimeoutMs,
    (hasSavedMethodType("apple_pay") && applePayReadiness->Option.isNone) ||
      (isGooglePayAuto && hasSavedMethodType("google_pay") && gPayReadiness->Option.isNone),
  )
  // Nothing on the list can be shown, e.g. Apple Pay alone on a browser that doesn't support it.
  let hasNothingToLoad = switch paymentMethodList {
  | LoadError(_) => !hasPaymentOrWalletOptions
  | Loaded(_) => !hasPaymentOrWalletOptions && !isWalletDecisionPending
  | Loading | SemiLoaded => false
  }
  let hasNoAllowedPaymentMethods =
    allowedPaymentMethods->Option.isSome &&
    hasNothingToLoad &&
    !hasSavedPaymentMethods &&
    !isShowPaymentMethodsDependingOnClickToPay &&
    !isSavedWalletDecisionPending

  // Progressive loading is ready once any section has loaded, otherwise once all have.
  let isElementReady = if shouldShowShimmer {
    false
  } else if shownSections->Array.length == 0 {
    hasNothingToLoad
  } else if optionAtomValue.enableProgressiveLoading {
    shownSections->Array.some(isLoaded => isLoaded)
  } else {
    // A wallet still deciding whether it can be shown would join its screen later.
    shownSections->Array.every(isLoaded => isLoaded) &&
    !(shouldRenderPaymentSection && isWalletDecisionPending) &&
    !(isSavedMethodsScreenShown && isSavedWalletDecisionPending)
  }

  // Re-armed by updateIntent once its refreshed list arrives, so a fresh ready follows it.
  let readyRearmCount = Jotai.useAtomValue(JotaiAtoms.readyRearmCount)

  // Lets options and selection derived in effects settle before emitting.
  let readySettleDelayMs = 50
  let hasLoggedElementRendered = React.useRef(false)
  React.useEffect(() => {
    let timeoutId = if isElementReady {
      Some(
        setTimeout(() => {
          if !hasLoggedElementRendered.current {
            hasLoggedElementRendered.current = true
            let eventName: HyperLoggerTypes.eventName = ELEMENT_RENDERED
            loggerState.setLogInfo(
              ~value=[
                (
                  "componentType",
                  CardThemeType.getPaymentModeToString(paymentType)->JSON.Encode.string,
                ),
              ]
              ->CommonUtils.getJsonStringFromArrayOfJson,
              ~eventName,
            )
          }
          SubscriptionEventHooks.emitReadyOnce(
            ~iframeId,
            ~elementType=CardThemeType.getPaymentModeToString(paymentType),
          )
        }, readySettleDelayMs),
      )
    } else {
      None
    }
    Some(() => timeoutId->Option.forEach(clearTimeout))
  }, (isElementReady, readyRearmCount))

  // Only the first screen is held back; later screens render as they load.
  let isReadyEmitted = SubscriptionEventHooks.useIsReadyEmitted()

  // Log the SDK's method lists initially and when they change, independently of ready.
  let isUpdatingIntent = Jotai.useAtomValue(JotaiAtoms.isUpdateIntentLoading)
  let lastLoggedMethods = React.useRef(None)
  React.useEffect(() => {
    if isReadyEmitted && !isUpdatingIntent {
      let methodsLog =
        [
          ("componentType", CardThemeType.getPaymentModeToString(paymentType)->JSON.Encode.string),
          ("payment_methods", paymentOptions->Array.map(JSON.Encode.string)->JSON.Encode.array),
          (
            "saved_methods",
            savedMethods
            ->Array.map(savedMethod =>
              savedMethod.paymentMethodType
              ->Option.getOr(savedMethod.paymentMethod)
              ->JSON.Encode.string
            )
            ->JSON.Encode.array,
          ),
          ("wallets", walletOptions->Array.map(JSON.Encode.string)->JSON.Encode.array),
          (
            "screen",
            (isSavedMethodsScreenShown ? "saved_methods" : "payment_methods")->JSON.Encode.string,
          ),
        ]
        ->CommonUtils.getJsonStringFromArrayOfJson
      if lastLoggedMethods.current !== Some(methodsLog) {
        lastLoggedMethods.current = Some(methodsLog)
        loggerState.setLogInfo(~eventName=PAYMENT_METHODS_RENDERED, ~value=methodsLog)
      }
    }
    None
  }, (
    isReadyEmitted,
    isUpdatingIntent,
    paymentType,
    paymentOptions,
    savedMethods,
    walletOptions,
    isSavedMethodsScreenShown,
    loggerState,
  ))

  let isContentGated = !optionAtomValue.enableProgressiveLoading && !isReadyEmitted
  // Wallet SDK iframes override visibility, so hide with opacity and block interaction with inert.
  // Zero height with clipping keeps the hidden content out of the scrollable area.
  let hiddenMountedStyle: JsxDOMStyle.t = {
    position: "absolute",
    top: "0",
    left: "0",
    right: "0",
    height: "0",
    overflow: "hidden",
    opacity: "0",
  }

  <>
    <RenderIf condition=isContentGated>
      <PaymentElementShimmer />
    </RenderIf>
    <div
      style={isContentGated ? hiddenMountedStyle : {display: "contents"}} inert=isContentGated>
      <RenderIf condition={paymentLabel->Option.isSome}>
        <div
          className="PaymentLabel text-2xl font-semibold text-[#151619] mb-6"
          role="heading"
          ariaLevel={1}>
          {paymentLabel->Option.getOr("")->React.string}
        </div>
      </RenderIf>
      {if shouldShowShimmer {
        if areClickToPayUIScriptsLoaded {
          <ClickToPayHelpers.SrcLoader />
        } else if groupSavedMethodsWithPaymentMethods || groupSavedMethodsSeparately {
          <PaymentElementShimmer />
        } else {
          <PaymentElementShimmer.SavedPaymentCardShimmer />
        }
      } else {
        <RenderIf condition=shouldShowSavedMethodsScreen>
          <ReadyHooks.provider value=reportSavedMethodsPending>
            <SavedMethods
              paymentToken
              setPaymentToken
              savedMethods
              loadSavedCards
              cvcProps
              sessions
              isClickToPayAuthenticateError
              setIsClickToPayAuthenticateError
              getVisaCards
              closeComponentIfSavedMethodsAreEmpty
            />
          </ReadyHooks.provider>
        </RenderIf>
      }}
      <RenderIf condition=shouldRenderPaymentSection>
        <div
          className="flex flex-col place-items-center"
          role="region"
          ariaLabel="Payment Section"
          tabIndex={0}>
          <ReadyHooks.provider value=reportWalletsPending>
            <ErrorBoundary
              key="payment_request_buttons_all"
              level={ErrorBoundary.RequestButton}
              componentName="PaymentRequestButtonElement">
              <PaymentRequestButtonElement sessions walletOptions />
            </ErrorBoundary>
          </ReadyHooks.provider>
          <RenderIf
            condition={paymentOptions->Array.length > 0 &&
            walletOptions->Array.length > 0 &&
            checkRenderOrComp(~walletOptions, ~isShowOrPayUsing, ~isShowOrPayUsingWhileLoading)}>
            <Or separatorText={layoutClass.separatorText} />
          </RenderIf>
          <ReadyHooks.provider value=reportPaymentMethodsPending>
            {switch layoutClass.\"type" {
            | Tabs =>
              <PaymentOptions
                setCardsContainerWidth
                cardOptions
                dropDownOptions
                checkoutEle
                cardShimmerCount
                cardProps
                expiryProps
                cvcProps
              />
            | Accordion =>
              <AccordionContainer paymentOptions checkoutEle cardProps expiryProps cvcProps />
            }}
          </ReadyHooks.provider>
        </div>
      </RenderIf>
      <RenderIf condition={shouldShowUseExistingMethodsButton}>
        <SwitchViewButton
          icon={<Icon name="circle_dots" size=20 width=19 />}
          title={localeString.useExistingPaymentMethods}
          onClick={_ => setShowPaymentMethodsScreen(_ => false)}
          ariaLabel="Click to use existing payment methods"
          onKeyDown={event => {
            let key = JsxEvent.Keyboard.key(event)
            let keyCode = JsxEvent.Keyboard.keyCode(event)
            if key == "Enter" || keyCode == 13 {
              setShowPaymentMethodsScreen(_ => false)
            }
          }}
        />
      </RenderIf>
      {if hasNoAllowedPaymentMethods {
        <ErrorBoundary.LoggedErrorTextAndImage
          divRef
          level={Top}
          reason=NoAllowedPaymentMethods
          componentType={CardThemeType.getPaymentModeToString(paymentType)}
        />
      } else {
        switch paymentMethodList {
        | LoadError(error) =>
          <RenderIf condition={paymentMethodListValue.payment_methods->Array.length === 0}>
            <ErrorBoundary.LoggedErrorTextAndImage
              divRef
              level={Top}
              reason=EmptyPaymentMethodList
              componentType={CardThemeType.getPaymentModeToString(paymentType)}
              details={error->LoggerUtils.getLoadErrorDetails}
            />
          </RenderIf>
        | _ =>
          <RenderIf
            condition={!displaySavedPaymentMethods &&
            paymentOptions->Array.length == 0 &&
            walletOptions->Array.length == 0}>
            {if isVgsScriptReady {
              <PaymentElementShimmer />
            } else {
              // VGS vault script failed → card was removed and no other method
              // remains. Surface the standard top-level error instead of an
              // indefinite shimmer.
              <ErrorBoundary.LoggedErrorTextAndImage
                divRef
                level={Top}
                reason=VaultScriptFailed
                componentType={CardThemeType.getPaymentModeToString(paymentType)}
              />
            }}
          </RenderIf>
        }
      }}
      <RenderIf condition={sdkHandleConfirmPayment.handleConfirm}>
        <div className="mt-4">
          <PayNowButton />
        </div>
      </RenderIf>
    </div>
    <PoweredBy />
  </>
}
