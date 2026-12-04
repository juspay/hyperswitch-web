type cvcIconStyle = Default | Hidden
type cardBrandIconStyle = Standard | Hidden | Animated | HideGeneric
type showTerms = Auto | Always | Never
type paymentMethodsArrangementForTabs = Default | Grid
type showType = Auto | Never
type redirectionInfo = ShowRedirectionInfo | HideRedirectionInfo
type layout = Accordion | Tabs
type groupingBehavior = {
  displayInSeparateScreen: bool,
  groupByPaymentMethods: bool,
}
type savedMethodCustomization = {
  groupingBehavior: groupingBehavior,
  maxItems: int,
  hideCardExpiry: bool,
  defaultCollapsed: bool,
  hiddenPaymentMethods: array<string>,
}
open Utils
open ErrorUtils

type showAddress = {
  line1: showType,
  line2: showType,
  city: showType,
  state: showType,
  country: showType,
  postal_code: showType,
}
type alias = {
  paymentMethodName: string,
  aliasName: string,
}
type customMethodNames = array<alias>
type address = {
  line1: string,
  line2: string,
  city: string,
  state: string,
  country: string,
  postal_code: string,
}
type addressType =
  | JSONString(string)
  | JSONObject(showAddress)

type details = {
  name: showType,
  email: showType,
  phone: showType,
  address: addressType,
}
type billingDetails = {
  name: string,
  email: string,
  phone: string,
  address: address,
}

type billing =
  | JSONString(string)
  | JSONObject(details)

type defaultValues = {billingDetails: billingDetails}

type fields = {billingDetails: billing}

type terms = {
  auBecsDebit: showTerms,
  bancontact: showTerms,
  card: showTerms,
  ideal: showTerms,
  sepaDebit: showTerms,
  sofort: showTerms,
  usBankAccount: showTerms,
}
type buttonHeight = Default | Custom
type heightType = ApplePay(int) | GooglePay(int) | Paypal(int) | Klarna(int) | SamsungPay(int)
type googlePayStyleType = Default | Buy | Donate | Checkout | Subscribe | Book | Pay | Order
type samsungPayStyleType = Buy

type paypalStyleType = Paypal | Checkout | Buynow | Pay | Installment
type applePayStyleType =
  | Default
  | Plain
  | Buy
  | Donate
  | SetUp
  | Book
  | Checkout
  | Subscribe
  | AddMoney
  | Contribute
  | Order
  | Reload
  | Rent
  | Support
  | Tip
  | TopUp
type styleType =
  | ApplePay(applePayStyleType)
  | GooglePay(googlePayStyleType)
  | Paypal(paypalStyleType)
  | SamsungPay(samsungPayStyleType)
type styleTypeArray = (styleType, styleType, styleType, styleType)
type theme = Dark | Light | Outline
type style = {
  type_: styleTypeArray,
  theme: theme,
  height: (heightType, heightType, heightType, heightType, heightType),
  buttonRadius: int,
}

type googlePayButtonColor = GPayDefault | GPayBlack | GPayWhite
type googlePayButtonBorderType = GPayDefaultBorder | GPayNoBorder
type paypalColor = PaypalGold | PaypalBlue | PaypalSilver | PaypalBlack | PaypalWhite
type paypalShape = PaypalRect | PaypalPill | PaypalSharp
type applePayButtonStyle = ApplePayBlack | ApplePayWhite | ApplePayWhiteOutline

type googlePayWalletConfig = {
  display: showType,
  buttonColor: googlePayButtonColor,
  buttonType: option<googlePayStyleType>,
  height: option<int>,
  buttonRadius: option<int>,
  buttonBorderType: googlePayButtonBorderType,
}

type paypalWalletConfig = {
  display: showType,
  color: option<paypalColor>,
  label: option<paypalStyleType>,
  height: option<int>,
  shape: paypalShape,
  borderRadius: option<int>,
}

type applePayWalletConfig = {
  display: showType,
  buttonStyle: option<applePayButtonStyle>,
  buttonType: applePayStyleType,
  height: option<int>,
  buttonRadius: option<int>,
}

type googlePayWalletField =
  GooglePayConfigString(showType) | GooglePayConfigObj(googlePayWalletConfig)
type paypalWalletField = PaypalConfigString(showType) | PaypalConfigObj(paypalWalletConfig)
type applePayWalletField = ApplePayConfigString(showType) | ApplePayConfigObj(applePayWalletConfig)

type wallets = {
  walletReturnUrl: string,
  applePay: applePayWalletField,
  googlePay: googlePayWalletField,
  payPal: paypalWalletField,
  klarna: showType,
  paze: showType,
  samsungPay: showType,
  style: style,
}
type business = {name: string}
type layoutConfig = {
  defaultCollapsed: bool,
  radios: bool,
  spacedAccordionItems: bool,
  maxAccordionItems: int,
  \"type": layout,
  savedMethodCustomization: savedMethodCustomization,
  paymentMethodsArrangementForTabs: paymentMethodsArrangementForTabs,
  displayOneClickPaymentMethodsOnTop: bool,
  showCheckedIconForSelection: bool,
  separatorText: option<string>,
  cvcIcon: cvcIconStyle,
  cardBrandIcon: cardBrandIconStyle,
}

type layoutType =
  | StringLayout(layout)
  | ObjectLayout(layoutConfig)

type customerCard = {
  scheme: option<string>,
  last4Digits: string,
  expiryMonth: string,
  expiryYear: string,
  cardToken: string,
  cardHolderName: option<string>,
  nickname: string,
  isClickToPayCard: bool,
  cardBin: string,
}
type bank = {mask: string}

type bankRedirect = {
  bankName: string,
  accountHolderName: string,
  mask: string,
}

type addressDetails = {
  line1: option<string>,
  line2: option<string>,
  line3: option<string>,
  city: option<string>,
  state: option<string>,
  country: option<string>,
  zip: option<string>,
}

type billingAddressPaymentMethod = {address: addressDetails}

type customerMethods = {
  paymentToken: string,
  customerId: string,
  paymentMethod: string,
  card: customerCard,
  paymentMethodType: option<string>,
  defaultPaymentMethodSet: bool,
  requiresCvv: bool,
  lastUsedAt: string,
  bank: bank,
  bankRedirect: bankRedirect,
  recurringEnabled: bool,
  billing: billingAddressPaymentMethod,
}

type savedCardsLoadState =
  LoadingSavedCards | LoadedSavedCards(array<customerMethods>, bool) | NoResult(bool)

type billingAddress = {
  isUseBillingAddress: bool,
  usePrefilledValues: showType,
}

type sdkHandleConfirmPayment = {
  handleConfirm: bool,
  buttonText?: string,
  confirmParams: ConfirmType.confirmParams,
}

type sdkHandleSavePayment = {
  handleSave: bool,
  buttonText?: string,
  confirmParams: ConfirmType.confirmParams,
}

type paymentMethodMessage = PaymentMessageTypes.message

type paymentMethodTypeConfig = {
  paymentMethodType: string,
  message: paymentMethodMessage,
  displaySavedPaymentMethodsCheckbox: option<bool>,
  savedPaymentMethodsCheckboxCheckedByDefault: option<bool>,
}

type paymentMethodConfig = {
  paymentMethod: string,
  message: paymentMethodMessage,
  displaySavedPaymentMethodsCheckbox: option<bool>,
  savedPaymentMethodsCheckboxCheckedByDefault: option<bool>,
  paymentMethodTypes: array<paymentMethodTypeConfig>,
}

type paymentMethodsConfig = array<paymentMethodConfig>

type allowedPaymentMethodType = {paymentMethodType: string}

type allowedPaymentMethod = {
  paymentMethod: string,
  paymentMethodTypes: option<array<allowedPaymentMethodType>>,
}

type options = {
  defaultValues: defaultValues,
  layout: layoutType,
  business: business,
  customerPaymentMethods: savedCardsLoadState,
  paymentMethodOrder: option<array<string>>,
  allowedPaymentMethods: option<array<allowedPaymentMethod>>,
  subscriptionEvents: option<array<PaymentEventTypes.events>>,
  displaySavedPaymentMethodsCheckbox: bool,
  displaySavedPaymentMethods: bool,
  savedPaymentMethodsCheckboxCheckedByDefault: bool,
  fields: fields,
  readOnly: bool,
  terms: terms,
  wallets: wallets,
  customMethodNames: customMethodNames,
  branding: showType,
  payButtonStyle: style,
  billingAddress: billingAddress,
  sdkHandleConfirmPayment: sdkHandleConfirmPayment,
  sdkHandleSavePayment: sdkHandleSavePayment,
  paymentMethodsHeaderText?: string,
  savedPaymentMethodsHeaderText?: string,
  hideExpiredPaymentMethods: bool,
  displayDefaultSavedPaymentIcon: bool,
  hideCardNicknameField: bool,
  displayBillingDetails: bool,
  customMessageForCardTerms: string,
  showShortSurchargeMessage: bool,
  paymentMethodsConfig: paymentMethodsConfig,
  alwaysSendCustomerAcceptance: bool,
  redirectionInfo: redirectionInfo,
  appearance: JSON.t,
  enableProgressiveLoading: bool,
}

type payerDetails = {
  email: option<string>,
  phone: option<string>,
}

let defaultCardDetails = {
  scheme: None,
  last4Digits: "",
  expiryMonth: "",
  expiryYear: "",
  cardToken: "",
  cardHolderName: None,
  nickname: "",
  isClickToPayCard: false,
  cardBin: "",
}

let defaultAddressDetails = {
  line1: None,
  line2: None,
  line3: None,
  city: None,
  state: None,
  country: None,
  zip: None,
}

let defaultDisplayBillingDetails = {
  address: defaultAddressDetails,
}

let defaultCustomerMethods = {
  paymentToken: "",
  customerId: "",
  paymentMethod: "",
  card: defaultCardDetails,
  paymentMethodType: None,
  defaultPaymentMethodSet: false,
  requiresCvv: true,
  lastUsedAt: "",
  bank: {mask: ""},
  bankRedirect: {bankName: "", accountHolderName: "", mask: ""},
  recurringEnabled: false,
  billing: defaultDisplayBillingDetails,
}
let defaultGroupingBehavior = {
  displayInSeparateScreen: true,
  groupByPaymentMethods: false,
}
let defaultSavedMethodCustomization = {
  groupingBehavior: defaultGroupingBehavior,
  maxItems: 4,
  hideCardExpiry: false,
  defaultCollapsed: true,
  hiddenPaymentMethods: [],
}

let defaultLayout = {
  defaultCollapsed: false,
  radios: false,
  spacedAccordionItems: false,
  maxAccordionItems: 4,
  \"type": Tabs,
  savedMethodCustomization: defaultSavedMethodCustomization,
  paymentMethodsArrangementForTabs: Default,
  displayOneClickPaymentMethodsOnTop: true,
  showCheckedIconForSelection: false,
  separatorText: None,
  cvcIcon: Default,
  cardBrandIcon: Standard,
}

let defaultAddress: address = {
  line1: "",
  line2: "",
  city: "",
  state: "",
  country: "",
  postal_code: "",
}
let defaultBillingDetails: billingDetails = {
  name: "",
  email: "",
  phone: "",
  address: defaultAddress,
}
let defaultBusiness = {
  name: "",
}
let defaultDefaultValues: defaultValues = {
  billingDetails: defaultBillingDetails,
}
let defaultshowAddress: showAddress = {
  line1: Auto,
  line2: Auto,
  city: Auto,
  state: Auto,
  country: Auto,
  postal_code: Auto,
}
let defaultNeverShowAddress: showAddress = {
  line1: Never,
  line2: Never,
  city: Never,
  state: Never,
  country: Never,
  postal_code: Never,
}

let defaultBilling: details = {
  name: Auto,
  email: Auto,
  phone: Auto,
  address: JSONObject(defaultshowAddress),
}
let defaultNeverBilling: details = {
  name: Never,
  email: Never,
  phone: Never,
  address: JSONObject(defaultNeverShowAddress),
}
let defaultTerms = {
  auBecsDebit: Auto,
  bancontact: Auto,
  card: Auto,
  ideal: Auto,
  sepaDebit: Auto,
  sofort: Auto,
  usBankAccount: Auto,
}
let defaultFields = {
  billingDetails: JSONObject(defaultBilling),
}
let defaultStyle = {
  type_: (ApplePay(Default), GooglePay(Default), Paypal(Paypal), SamsungPay(Buy)),
  theme: Light,
  height: (ApplePay(48), GooglePay(48), Paypal(48), Klarna(48), SamsungPay(48)),
  buttonRadius: 2,
}
let defaultWallets = {
  walletReturnUrl: "",
  applePay: ApplePayConfigString(Auto),
  googlePay: GooglePayConfigString(Auto),
  payPal: PaypalConfigString(Auto),
  klarna: Auto,
  paze: Auto,
  samsungPay: Auto,
  style: defaultStyle,
}
let defaultBillingAddress = {
  isUseBillingAddress: false,
  usePrefilledValues: Auto,
}

let defaultSdkHandleConfirmPayment = {
  handleConfirm: false,
  confirmParams: ConfirmType.defaultConfirm,
}

let defaultSdkHandleSavePayment = {
  handleSave: false,
  confirmParams: ConfirmType.defaultConfirm,
}

let defaultRedirectionInfo = ShowRedirectionInfo

let defaultOptions = {
  defaultValues: defaultDefaultValues,
  business: defaultBusiness,
  customerPaymentMethods: LoadingSavedCards,
  layout: ObjectLayout(defaultLayout),
  paymentMethodOrder: None,
  allowedPaymentMethods: None,
  subscriptionEvents: None,
  fields: defaultFields,
  displaySavedPaymentMethodsCheckbox: true,
  displaySavedPaymentMethods: true,
  savedPaymentMethodsCheckboxCheckedByDefault: false,
  readOnly: false,
  terms: defaultTerms,
  branding: Auto,
  wallets: defaultWallets,
  payButtonStyle: defaultStyle,
  customMethodNames: [],
  billingAddress: defaultBillingAddress,
  sdkHandleConfirmPayment: defaultSdkHandleConfirmPayment,
  sdkHandleSavePayment: defaultSdkHandleSavePayment,
  hideExpiredPaymentMethods: false,
  displayDefaultSavedPaymentIcon: true,
  hideCardNicknameField: false,
  displayBillingDetails: false,
  customMessageForCardTerms: "",
  showShortSurchargeMessage: false,
  paymentMethodsConfig: [],
  alwaysSendCustomerAcceptance: false,
  redirectionInfo: defaultRedirectionInfo,
  appearance: Dict.make()->JSON.Encode.object,
  enableProgressiveLoading: true,
}

let getMessageDisplayMode = (str, key) => {
  switch str {
  | "default_sdk_message" => #default_sdk_message
  | "custom_message" => #custom_message
  | "hidden" => #hidden
  | str => {
      str->unknownPropValueWarning(["default_sdk_message", "custom_message", "hidden"], key)
      #default_sdk_message
    }
  }
}

let defaultPaymentMethodMessage: paymentMethodMessage = {
  value: None,
  displayMode: Some(#default_sdk_message),
  elementStyles: {action: {}},
}

let getPaymentMethodMessage = (dict, logger, context): paymentMethodMessage => {
  let messageDict = dict->getDictFromDict("message")
  if messageDict->Dict.toArray->Array.length > 0 {
    unknownKeysWarning(
      ["value", "displayMode", "elementStyles"],
      messageDict,
      context ++ ".message",
    )
    let decoded =
      messageDict
      ->JSON.Encode.object
      ->PaymentMessageUtils.readMessage
      ->Option.getOr(defaultPaymentMethodMessage)
    let value =
      messageDict
      ->getOptionString("value")
      ->Option.map(text => [PaymentMessageTypes.Text(text)])
      ->Option.orElse(decoded.value)
    let displayMode = if messageDict->getDictIsSome("displayMode") {
      messageDict
      ->getWarningString("displayMode", "default_sdk_message", ~logger)
      ->getMessageDisplayMode(context ++ ".message.displayMode")
      ->Some
    } else {
      Some(value->Option.isSome ? #custom_message : #default_sdk_message)
    }
    {
      value,
      displayMode,
      elementStyles: decoded.elementStyles,
    }
  } else {
    defaultPaymentMethodMessage
  }
}

let getPaymentMethodTypeConfig = (json, logger, paymentMethod) => {
  let context = "options.paymentMethodsConfig." ++ paymentMethod
  unknownKeysWarning(
    [
      "paymentMethodType",
      "message",
      "displaySavedPaymentMethodsCheckbox",
      "savedPaymentMethodsCheckboxCheckedByDefault",
    ],
    json,
    context,
  )
  {
    paymentMethodType: json->getWarningString("paymentMethodType", "", ~logger),
    message: getPaymentMethodMessage(json, logger, context),
    displaySavedPaymentMethodsCheckbox: getOptionBool(json, "displaySavedPaymentMethodsCheckbox"),
    savedPaymentMethodsCheckboxCheckedByDefault: getOptionBool(
      json,
      "savedPaymentMethodsCheckboxCheckedByDefault",
    ),
  }
}

let getPaymentMethodConfig = (json, logger) => {
  unknownKeysWarning(
    [
      "paymentMethod",
      "message",
      "displaySavedPaymentMethodsCheckbox",
      "savedPaymentMethodsCheckboxCheckedByDefault",
      "paymentMethodTypes",
    ],
    json,
    "options.paymentMethodsConfig",
  )
  let paymentMethod = json->getWarningString("paymentMethod", "", ~logger)
  {
    paymentMethod,
    message: getPaymentMethodMessage(
      json,
      logger,
      "options.paymentMethodsConfig." ++ paymentMethod,
    ),
    displaySavedPaymentMethodsCheckbox: getOptionBool(json, "displaySavedPaymentMethodsCheckbox"),
    savedPaymentMethodsCheckboxCheckedByDefault: getOptionBool(
      json,
      "savedPaymentMethodsCheckboxCheckedByDefault",
    ),
    paymentMethodTypes: json
    ->getArrayOfObjectsFromDict("paymentMethodTypes")
    ->Array.map(pmTypeJson => getPaymentMethodTypeConfig(pmTypeJson, logger, paymentMethod)),
  }
}

let getPaymentMethodsConfig = (dict, str, logger) => {
  dict
  ->getArrayOfObjectsFromDict(str)
  ->Array.map(json => getPaymentMethodConfig(json, logger))
}

// An omitted type list allows the method group. Empty/invalid lists allow none.
let getAllowedPaymentMethods = (dict): option<array<allowedPaymentMethod>> => {
  switch dict->Dict.get("allowedPaymentMethods") {
  | None => None
  | Some(value) =>
    if value === JSON.Encode.null {
      None
    } else {
      let invalid = ref(false)
      let decodeArray = value => switch value->JSON.Decode.array {
      | Some(values) => values
      | None =>
        invalid := true
        []
      }
      let decodeObject = value => switch value->JSON.Decode.object {
      | Some(value) => value
      | None =>
        invalid := true
        Dict.make()
      }
      let allowed = value->decodeArray->Array.filterMap(value => {
        let method = decodeObject(value)
        let paymentMethod = method->getString("paymentMethod", "")
        let paymentMethodTypes = method->Dict.get("paymentMethodTypes")->Option.map(value =>
          value->decodeArray->Array.filterMap(value => {
            let typeConfig = decodeObject(value)
            let paymentMethodType = typeConfig->getOptionString("paymentMethodType")->getNonEmptyOption
            if paymentMethodType->Option.isNone ||
              typeConfig->Dict.keysToArray->Array.some(key => key !== "paymentMethodType") {
              invalid := true
            }
            paymentMethodType->Option.map(paymentMethodType => {paymentMethodType: paymentMethodType})
          })
        )
        if method->Dict.keysToArray->Array.some(key => key !== "paymentMethod" && key !== "paymentMethodTypes") {
          invalid := true
        }
        // A legacy flat type must not silently allow the whole family.
        if paymentMethod !== "" && method->Dict.get("paymentMethodType")->Option.isNone {
          Some({paymentMethod, paymentMethodTypes})
        } else {
          invalid := true
          None
        }
      })
      if invalid.contents {
        Console.warn("Invalid options.allowedPaymentMethods: expected [{ paymentMethod: string, paymentMethodTypes?: [{ paymentMethodType: string }] }]. Invalid entries are ignored; invalid type lists allow no types.")
      }
      Some(allowed)
    }
  }
}

let getLayout = str => {
  switch str {
  | "tabs" => Tabs
  | "accordion" => Accordion
  | str => {
      str->unknownPropValueWarning(["tabs", "accordion"], "options.layout")
      Tabs
    }
  }
}

let getPaymentMethodsArrangementForTabs = str => {
  switch str {
  | "grid" => Grid
  | "default" => Default
  | str => {
      str->unknownPropValueWarning(["grid", "default"], "options.paymentMethodsArrangementForTabs")
      Default
    }
  }
}

let getCvcIconStyle = (str): cvcIconStyle => {
  switch str {
  | "hidden" => Hidden
  | "" | "default" => Default
  | str => {
      str->unknownPropValueWarning(["hidden", "default"], "options.layout.cvcIcon")
      Default
    }
  }
}

let getCardBrandIconStyle = (str): cardBrandIconStyle => {
  switch str {
  | "hidden" => Hidden
  | "animated" => Animated
  | "hideGeneric" => HideGeneric
  | "" | "standard" => Standard
  | str => {
      str->unknownPropValueWarning(
        ["standard", "hidden", "animated", "hideGeneric"],
        "options.layout.cardBrandIcon",
      )
      Standard
    }
  }
}

let getAddress = (dict, str, logger) => {
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.object)
  ->Option.map(json => {
    let countryData = CountryStateDataRefs.countryDataRef.contents
    let countryNames = getCountryNames(countryData)
    unknownKeysWarning(
      ["line1", "line2", "city", "state", "country", "postal_code"],
      json,
      "options.defaultValues.billingDetails.address",
    )
    let country = getWarningString(json, "country", "", ~logger)
    if country != "" {
      unknownPropValueWarning(
        country,
        countryNames,
        "options.defaultValues.billingDetails.address.country",
      )
    }
    {
      line1: getWarningString(json, "line1", "", ~logger),
      line2: getWarningString(json, "line2", "", ~logger),
      city: getWarningString(json, "city", "", ~logger),
      state: getWarningString(json, "state", "", ~logger),
      country,
      postal_code: getWarningString(json, "postal_code", "", ~logger),
    }
  })
  ->Option.getOr(defaultAddress)
}
let getBillingDetails = (dict, str, logger) => {
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.object)
  ->Option.map(json => {
    unknownKeysWarning(
      ["name", "email", "phone", "address"],
      json,
      "options.defaultValues.billingDetails",
    )
    {
      name: getWarningString(json, "name", "", ~logger),
      email: getWarningString(json, "email", "", ~logger),
      phone: getWarningString(json, "phone", "", ~logger),
      address: getAddress(json, "address", logger),
    }
  })
  ->Option.getOr(defaultBillingDetails)
}

let getDefaultValues = (dict, str, logger) => {
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.object)
  ->Option.map(json => {
    unknownKeysWarning(["billingDetails"], json, "options.defaultValues")
    let defaultValues: defaultValues = {
      billingDetails: getBillingDetails(json, "billingDetails", logger),
    }
    defaultValues
  })
  ->Option.getOr(defaultDefaultValues)
}
let getBusiness = (dict, str, logger) => {
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.object)
  ->Option.map(json => {
    unknownKeysWarning(["name"], json, "options.business")
    {
      name: getWarningString(json, "name", "", ~logger),
    }
  })
  ->Option.getOr(defaultBusiness)
}
let getShowType = (str, key) => {
  switch str {
  | "auto" => Auto
  | "never" => Never
  | str => {
      str->unknownPropValueWarning(["auto", "never"], key)
      Auto
    }
  }
}
let getApplePayType = str => {
  switch str {
  | "default" => ApplePay(Default)
  | "plain" => ApplePay(Plain)
  | "buy" => ApplePay(Buy)
  | "donate" => ApplePay(Donate)
  | "set-up" | "setup" => ApplePay(SetUp)
  | "book" => ApplePay(Book)
  | "check-out" | "checkout" => ApplePay(Checkout)
  | "subscribe" => ApplePay(Subscribe)
  | "add-money" | "addmoney" => ApplePay(AddMoney)
  | "contribute" => ApplePay(Contribute)
  | "order" => ApplePay(Order)
  | "reload" => ApplePay(Reload)
  | "rent" => ApplePay(Rent)
  | "support" => ApplePay(Support)
  | "tip" => ApplePay(Tip)
  | "top-up" | "topup" => ApplePay(TopUp)
  | _ => ApplePay(Plain)
  }
}
let getGooglePayType = str => {
  switch str {
  | "buy"
  | "buynow" =>
    GooglePay(Buy)
  | "book" => GooglePay(Book)
  | "pay" => GooglePay(Pay)
  | "donate" => GooglePay(Donate)
  | "check-out"
  | "checkout" =>
    GooglePay(Checkout)
  | "order" => GooglePay(Order)
  | "subscribe" => GooglePay(Subscribe)
  | "default"
  | "plain"
  | _ =>
    GooglePay(Default)
  }
}
let getSamsungPayType = str => {
  switch str {
  | _ => SamsungPay(Buy)
  }
}
let getPayPalType = str => {
  switch str {
  | "check-out"
  | "checkout" =>
    Paypal(Checkout)
  | "installment" => Paypal(Installment)
  | "buy"
  | "buynow" =>
    Paypal(Buynow)
  | "pay" => Paypal(Pay)
  | "paypal"
  | _ =>
    Paypal(Paypal)
  }
}
let getTypeArray = str => {
  let goodVals = [
    "checkout",
    "pay",
    "buy",
    "installment",
    "pay",
    "default",
    "book",
    "donate",
    "order",
    "addmoney",
    "topup",
    "rent",
    "subscribe",
    "reload",
    "support",
    "tip",
    "contribute",
  ]
  if !Array.includes(goodVals, str) {
    str->unknownPropValueWarning(goodVals, "options.wallets.style.type")
  }
  (str->getApplePayType, str->getGooglePayType, str->getPayPalType, str->getSamsungPayType)
}

let getShowDetails = (~billingDetails) => {
  switch billingDetails {
  | JSONObject(obj) => obj
  | JSONString(str) =>
    str->getShowType("fields.billingDetails") == Never ? defaultNeverBilling : defaultBilling
  }
}
let getShowAddressDetails = (~billingDetails) => {
  switch billingDetails {
  | JSONObject(obj) =>
    switch obj.address {
    | JSONString(str) =>
      str->getShowType("fields.billingDetails.address") == Never
        ? defaultNeverShowAddress
        : defaultshowAddress
    | JSONObject(obj) => obj
    }
  | JSONString(str) =>
    str->getShowType("fields.billingDetails") == Never
      ? defaultNeverShowAddress
      : defaultshowAddress
  }
}

let getShowTerms: (string, string) => showTerms = (str, key) => {
  switch str {
  | "auto" => Auto
  | "always" => Always
  | "never" => Never
  | str => {
      str->unknownPropValueWarning(["auto", "always", "never"], key)
      Auto
    }
  }
}

let getShowAddress = (dict, str, logger) => {
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.object)
  ->Option.map(json => {
    let x: showAddress = {
      line1: getWarningString(json, "line1", "auto", ~logger)->getShowType(
        "options.fields.address.line1",
      ),
      line2: getWarningString(json, "line2", "auto", ~logger)->getShowType(
        "options.fields.address.line2",
      ),
      city: getWarningString(json, "city", "auto", ~logger)->getShowType(
        "options.fields.address.city",
      ),
      state: getWarningString(json, "state", "auto", ~logger)->getShowType(
        "options.fields.address.state",
      ),
      country: getWarningString(json, "country", "auto", ~logger)->getShowType(
        "options.fields.address.country",
      ),
      postal_code: getWarningString(json, "postal_code", "auto", ~logger)->getShowType(
        "options.fields.name.postal_code",
      ),
    }
    x
  })
  ->Option.getOr(defaultshowAddress)
}
let getDeatils = (val, logger) => {
  switch val->JSON.Classify.classify {
  | String(str) => JSONString(str)
  | Object(json) =>
    JSONObject({
      name: getWarningString(json, "name", "auto", ~logger)->getShowType("options.fields.name"),
      email: getWarningString(json, "email", "auto", ~logger)->getShowType("options.fields.email"),
      phone: getWarningString(json, "phone", "auto", ~logger)->getShowType("options.fields.phone"),
      address: JSONObject(getShowAddress(json, "address", logger)),
    })
  | _ => JSONString("")
  }
}
let getBilling = (dict, str, logger) => {
  dict
  ->Dict.get(str)
  ->Option.map(json => json->getDeatils(logger))
  ->Option.getOr(defaultFields.billingDetails)
}
let getFields: (Dict.t<JSON.t>, string, 'a) => fields = (dict, str, logger) => {
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.object)
  ->Option.map(json => {
    let defaultFields: fields = {
      billingDetails: getBilling(json, "billingDetails", logger),
    }
    defaultFields
  })
  ->Option.getOr(defaultFields)
}

let getGroupingBehaviorFromString = str => {
  switch str {
  | "groupByPaymentMethods" => {displayInSeparateScreen: false, groupByPaymentMethods: true}
  | "default" => defaultGroupingBehavior
  | str => {
      str->unknownPropValueWarning(
        ["groupByPaymentMethods", "default"],
        "options.layout.savedMethodCustomization.groupingBehavior",
      )
      defaultGroupingBehavior
    }
  }
}

let getGroupingBehaviorFromObject = (json, ~logger) => {
  unknownKeysWarning(
    ["displayInSeparateScreen", "groupByPaymentMethods"],
    json,
    "options.layout.savedMethodCustomization.groupingBehavior",
  )
  {
    displayInSeparateScreen: getBoolWithWarning(json, "displayInSeparateScreen", true, ~logger),
    groupByPaymentMethods: getBoolWithWarning(json, "groupByPaymentMethods", false, ~logger),
  }
}

let getGroupingBehavior = (dict, ~logger) => {
  dict
  ->Dict.get("groupingBehavior")
  ->Option.map(val => {
    switch val->JSON.Classify.classify {
    | String(str) => str->getGroupingBehaviorFromString
    | Object(json) => json->getGroupingBehaviorFromObject(~logger)
    | _ => defaultGroupingBehavior
    }
  })
  ->Option.getOr(defaultGroupingBehavior)
}

let getMaxItems = (dict, key, default, ~logger) => {
  let parsedMaxItems = getNumberWithWarning(dict, key, default, ~logger)
  if parsedMaxItems > 0 {
    parsedMaxItems
  } else {
    valueOutRangeWarning(
      parsedMaxItems,
      "options.layout.savedMethodCustomization.maxItems",
      "[>0] - maxItems must be a positive number. Value set to default (4)",
      ~logger,
    )
    default
  }
}

let getSavedMethodCustomization = (dict, str, logger) => {
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.object)
  ->Option.map(json => {
    unknownKeysWarning(
      [
        "groupingBehavior",
        "maxItems",
        "hideCardExpiry",
        "defaultCollapsed",
        "hiddenPaymentMethods",
      ],
      json,
      "options.layout.savedMethodCustomization",
    )
    {
      groupingBehavior: json->getGroupingBehavior(~logger),
      maxItems: getMaxItems(json, "maxItems", 4, ~logger),
      hideCardExpiry: getBool(json, "hideCardExpiry", false),
      defaultCollapsed: getBoolWithWarning(json, "defaultCollapsed", true, ~logger),
      hiddenPaymentMethods: json->getStrArray("hiddenPaymentMethods"),
    }
  })
  ->Option.getOr(defaultSavedMethodCustomization)
}

let getLayoutValues = (val, logger) => {
  switch val->JSON.Classify.classify {
  | String(str) => StringLayout(str->getLayout)
  | Object(json) =>
    ObjectLayout({
      let layoutType = getWarningString(json, "type", "tabs", ~logger)
      let paymentMethodsArrangementForTabsType = getWarningString(
        json,
        "paymentMethodsArrangementForTabs",
        "default",
        ~logger,
      )
      unknownKeysWarning(
        [
          "defaultCollapsed",
          "radios",
          "spacedAccordionItems",
          "type",
          "maxAccordionItems",
          "savedMethodCustomization",
          "paymentMethodsArrangementForTabs",
          "displayOneClickPaymentMethodsOnTop",
          "showCheckedIconForSelection",
          "separatorText",
          "cvcIcon",
          "cardBrandIcon",
        ],
        json,
        "options.layout",
      )
      {
        defaultCollapsed: getBoolWithWarning(json, "defaultCollapsed", false, ~logger),
        radios: getBoolWithWarning(json, "radios", false, ~logger),
        spacedAccordionItems: getBoolWithWarning(json, "spacedAccordionItems", false, ~logger),
        maxAccordionItems: getNumberWithWarning(json, "maxAccordionItems", 4, ~logger),
        \"type": layoutType->getLayout,
        savedMethodCustomization: getSavedMethodCustomization(
          json,
          "savedMethodCustomization",
          logger,
        ),
        paymentMethodsArrangementForTabs: paymentMethodsArrangementForTabsType->getPaymentMethodsArrangementForTabs,
        displayOneClickPaymentMethodsOnTop: getBoolWithWarning(
          json,
          "displayOneClickPaymentMethodsOnTop",
          true,
          ~logger,
        ),
        showCheckedIconForSelection: getBoolWithWarning(
          json,
          "showCheckedIconForSelection",
          false,
          ~logger,
        ),
        separatorText: getOptionString(json, "separatorText"),
        cvcIcon: getWarningString(json, "cvcIcon", "", ~logger)->getCvcIconStyle,
        cardBrandIcon: getWarningString(
          json,
          "cardBrandIcon",
          "standard",
          ~logger,
        )->getCardBrandIconStyle,
      }
    })
  | _ => StringLayout(Tabs)
  }
}
let getTerms = (dict, str, logger) => {
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.object)
  ->Option.map(json => {
    unknownKeysWarning(
      ["auBecsDebit", "bancontact", "card", "ideal", "sepaDebit", "sofort", "usBankAccount"],
      json,
      "options.terms",
    )
    {
      auBecsDebit: getWarningString(json, "auBecsDebit", "auto", ~logger)->getShowTerms(
        "options.terms.auBecsDebit",
      ),
      bancontact: getWarningString(json, "bancontact", "auto", ~logger)->getShowTerms(
        "options.terms.bancontact",
      ),
      card: getWarningString(json, "card", "auto", ~logger)->getShowTerms("options.terms.card"),
      ideal: getWarningString(json, "ideal", "auto", ~logger)->getShowTerms("options.terms.ideal"),
      sepaDebit: getWarningString(json, "sepaDebit", "auto", ~logger)->getShowTerms(
        "options.terms.sepaDebit",
      ),
      sofort: getWarningString(json, "sofort", "auto", ~logger)->getShowTerms(
        "options.terms.sofort",
      ),
      usBankAccount: getWarningString(json, "usBankAccount", "auto", ~logger)->getShowTerms(
        "options.terms.usBankAccount",
      ),
    }
  })
  ->Option.getOr(defaultTerms)
}
let getApplePayHeight: (int, 'a) => heightType = (val, logger) => {
  if val >= 45 {
    ApplePay(val)
  } else {
    valueOutRangeWarning(
      val,
      "options.style.height",
      "[h>=45] - ApplePay. Value set to min",
      ~logger,
    )
    ApplePay(48)
  }
}

let getGooglePayHeight: (int, 'a) => heightType = (val, logger) => {
  if val >= 45 {
    GooglePay(val)
  } else {
    valueOutRangeWarning(
      val,
      "options.style.height",
      "[h>=45] - GooglePay. Value set to min",
      ~logger,
    )
    GooglePay(48)
  }
}

let getSamsungPayHeight: (int, 'a) => heightType = (val, logger) => {
  if val >= 45 {
    SamsungPay(val)
  } else {
    valueOutRangeWarning(
      val,
      "options.style.height",
      "[h>=45] - SamsungPay. Value set to min",
      ~logger,
    )
    SamsungPay(48)
  }
}

let getPaypalHeight: (int, 'a) => heightType = (val, logger) => {
  if val < 25 {
    valueOutRangeWarning(val, "options.style.height", "[25-55] - Paypal. Value set to min", ~logger)
    Paypal(25)
  } else if val > 55 {
    valueOutRangeWarning(val, "options.style.height", "[25-55] - Paypal. Value set to max", ~logger)
    Paypal(55)
  } else {
    Paypal(val)
  }
}

let getKlarnaHeight: (int, 'a) => heightType = (val, logger) => {
  if val < 40 {
    valueOutRangeWarning(val, "options.style.height", "[40-60] - Klarna. Value set to min", ~logger)
    Klarna(40)
  } else if val > 60 {
    valueOutRangeWarning(val, "options.style.height", "[40-60] - Paypal. Value set to max", ~logger)
    Klarna(60)
  } else {
    Klarna(val)
  }
}

let getTheme = str => {
  switch str {
  | "outline" => Outline
  | "light" => Light
  | "dark" => Dark
  | _ =>
    str->unknownPropValueWarning(["outline", "light", "dark"], "options.styles.theme")
    Dark
  }
}
let getHeightArray = (val, logger) => {
  (
    val->getApplePayHeight(logger),
    val->getGooglePayHeight(logger),
    val->getPaypalHeight(logger),
    val->getKlarnaHeight(logger),
    val->getSamsungPayHeight(logger),
  )
}
let getStyle = (dict, str, logger) => {
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.object)
  ->Option.map(json => {
    unknownKeysWarning(["type", "theme", "height"], json, "options.wallets.style")
    let style = {
      type_: getWarningString(json, "type", "", ~logger)->getTypeArray,
      theme: getWarningString(json, "theme", "", ~logger)->getTheme,
      height: getNumberWithWarning(json, "height", 48, ~logger)->getHeightArray(logger),
      buttonRadius: getNumberWithWarning(json, "buttonRadius", 2, ~logger),
    }
    style
  })
  ->Option.getOr(defaultStyle)
}

let getGooglePayWalletConfig = (json, logger) => {
  unknownKeysWarning(
    ["display", "buttonColor", "buttonType", "height", "buttonRadius", "buttonBorderType"],
    json,
    "options.wallets.googlePay",
  )
  {
    display: getWarningString(json, "display", "auto", ~logger)->getShowType(
      "options.wallets.googlePay.display",
    ),
    buttonColor: switch json->Dict.get("buttonColor")->Option.flatMap(JSON.Decode.string) {
    | Some("black") => GPayBlack
    | Some("white") => GPayWhite
    | Some("default") | None => GPayDefault
    | Some(v) =>
      v->unknownPropValueWarning(
        ["black", "white", "default"],
        "options.wallets.googlePay.buttonColor",
      )
      GPayDefault
    },
    buttonType: json
    ->Dict.get("buttonType")
    ->Option.flatMap(JSON.Decode.string)
    ->Option.map(getGooglePayType)
    ->Option.map(t =>
      switch t {
      | GooglePay(v) => v
      | _ => Default
      }
    ),
    height: json->Dict.get("height")->Option.flatMap(JSON.Decode.float)->Option.map(Int.fromFloat),
    buttonRadius: json
    ->Dict.get("buttonRadius")
    ->Option.flatMap(JSON.Decode.float)
    ->Option.map(Int.fromFloat),
    buttonBorderType: switch json
    ->Dict.get("buttonBorderType")
    ->Option.flatMap(JSON.Decode.string) {
    | Some("no_border") => GPayNoBorder
    | Some("default_border") | None => GPayDefaultBorder
    | Some(v) =>
      v->unknownPropValueWarning(
        ["no_border", "default_border"],
        "options.wallets.googlePay.buttonBorderType",
      )
      GPayDefaultBorder
    },
  }
}

let getPaypalWalletConfig = (json, logger) => {
  unknownKeysWarning(
    ["display", "color", "label", "height", "shape", "borderRadius"],
    json,
    "options.wallets.payPal",
  )
  {
    display: getWarningString(json, "display", "auto", ~logger)->getShowType(
      "options.wallets.payPal.display",
    ),
    color: switch json->Dict.get("color")->Option.flatMap(JSON.Decode.string) {
    | Some("gold") => Some(PaypalGold)
    | Some("blue") => Some(PaypalBlue)
    | Some("silver") => Some(PaypalSilver)
    | Some("black") => Some(PaypalBlack)
    | Some("white") => Some(PaypalWhite)
    | None => None
    | Some(v) =>
      v->unknownPropValueWarning(
        ["gold", "blue", "silver", "black", "white"],
        "options.wallets.payPal.color",
      )
      None
    },
    label: json
    ->Dict.get("label")
    ->Option.flatMap(JSON.Decode.string)
    ->Option.map(getPayPalType)
    ->Option.map(t =>
      switch t {
      | Paypal(v) => Some(v)
      | _ => None
      }
    )
    ->Option.getOr(None),
    height: json->Dict.get("height")->Option.flatMap(JSON.Decode.float)->Option.map(Int.fromFloat),
    shape: switch json->Dict.get("shape")->Option.flatMap(JSON.Decode.string) {
    | Some("pill") => PaypalPill
    | Some("sharp") => PaypalSharp
    | Some("rect") | None => PaypalRect
    | Some(v) =>
      v->unknownPropValueWarning(["rect", "pill", "sharp"], "options.wallets.payPal.shape")
      PaypalRect
    },
    borderRadius: json
    ->Dict.get("borderRadius")
    ->Option.flatMap(JSON.Decode.float)
    ->Option.map(Int.fromFloat),
  }
}

let getGooglePayWalletField = (dict, key, logger) => {
  switch dict->Dict.get(key) {
  | None => GooglePayConfigString(Auto)
  | Some(json) =>
    switch JSON.Decode.string(json) {
    | Some(str) => GooglePayConfigString(str->getShowType(`options.wallets.${key}`))
    | None =>
      switch JSON.Decode.object(json) {
      | Some(obj) => GooglePayConfigObj(getGooglePayWalletConfig(obj, logger))
      | None => GooglePayConfigString(Auto)
      }
    }
  }
}

let getPaypalWalletField = (dict, key, logger) => {
  switch dict->Dict.get(key) {
  | None => PaypalConfigString(Auto)
  | Some(json) =>
    switch JSON.Decode.string(json) {
    | Some(str) => PaypalConfigString(str->getShowType(`options.wallets.${key}`))
    | None =>
      switch JSON.Decode.object(json) {
      | Some(obj) => PaypalConfigObj(getPaypalWalletConfig(obj, logger))
      | None => PaypalConfigString(Auto)
      }
    }
  }
}

let getApplePayWalletConfig = (json, logger) => {
  unknownKeysWarning(
    ["display", "buttonStyle", "buttonType", "height", "buttonRadius"],
    json,
    "options.wallets.applePay",
  )
  {
    display: getWarningString(json, "display", "auto", ~logger)->getShowType(
      "options.wallets.applePay.display",
    ),
    buttonStyle: switch json->Dict.get("buttonStyle")->Option.flatMap(JSON.Decode.string) {
    | Some("white") => Some(ApplePayWhite)
    | Some("white-outline") => Some(ApplePayWhiteOutline)
    | Some("black") => Some(ApplePayBlack)
    | None => None
    | Some(v) =>
      v->unknownPropValueWarning(
        ["black", "white", "white-outline"],
        "options.wallets.applePay.buttonStyle",
      )
      None
    },
    buttonType: json
    ->Dict.get("buttonType")
    ->Option.flatMap(JSON.Decode.string)
    ->Option.map(getApplePayType)
    ->Option.map(t =>
      switch t {
      | ApplePay(v) => v
      | _ => Plain
      }
    )
    ->Option.getOr(Plain),
    height: json->Dict.get("height")->Option.flatMap(JSON.Decode.float)->Option.map(Int.fromFloat),
    buttonRadius: json
    ->Dict.get("buttonRadius")
    ->Option.flatMap(JSON.Decode.float)
    ->Option.map(Int.fromFloat),
  }
}

let getApplePayWalletField = (dict, key, logger) => {
  switch dict->Dict.get(key) {
  | None => ApplePayConfigString(Auto)
  | Some(json) =>
    switch JSON.Decode.string(json) {
    | Some(str) => ApplePayConfigString(str->getShowType(`options.wallets.${key}`))
    | None =>
      switch JSON.Decode.object(json) {
      | Some(obj) => ApplePayConfigObj(getApplePayWalletConfig(obj, logger))
      | None => ApplePayConfigString(Auto)
      }
    }
  }
}

let getWallets = (dict, str, logger) => {
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.object)
  ->Option.map(json => {
    unknownKeysWarning(
      [
        "applePay",
        "googlePay",
        "style",
        "walletReturnUrl",
        "payPal",
        "klarna",
        "samsungPay",
        "paze",
      ],
      json,
      "options.wallets",
    )

    {
      walletReturnUrl: getRequiredString(json, "walletReturnUrl", "", ~logger),
      applePay: getApplePayWalletField(json, "applePay", logger),
      googlePay: getGooglePayWalletField(json, "googlePay", logger),
      payPal: getPaypalWalletField(json, "payPal", logger),
      klarna: getWarningString(json, "klarna", "auto", ~logger)->getShowType(
        "options.wallets.klarna",
      ),
      paze: getWarningString(json, "paze", "auto", ~logger)->getShowType("options.wallets.paze"),
      samsungPay: getWarningString(json, "samsungPay", "auto", ~logger)->getShowType(
        "options.wallets.samsungPay",
      ),
      style: getStyle(json, "style", logger),
    }
  })
  ->Option.getOr(defaultWallets)
}

let getRedirectionInfo = (dict, str, logger) => {
  let value = getWarningString(dict, str, "show", ~logger)
  switch value {
  | "hidden" => HideRedirectionInfo
  | "show" => ShowRedirectionInfo
  | str => {
      str->unknownPropValueWarning(["show", "hidden"], "options.redirectionInfo")
      ShowRedirectionInfo
    }
  }
}

let getLayout = (dict, str, logger) => {
  dict
  ->Dict.get(str)
  ->Option.map(json => {
    json->getLayoutValues(logger)
  })
  ->Option.getOr(ObjectLayout(defaultLayout))
}

// Single shared mapper for the customerCard field shape, called both by the
// old `getCardDetails` (unwrapping a sibling `card` key) and the new
// clientList path (unwrapping `payment_method_data.card`) — so there is
// exactly one place that knows the customerCard field mapping.
let cardJsonToCustomerCard: Dict.t<JSON.t> => customerCard = json => {
  {
    scheme: Some(getString(json, "scheme", "")),
    last4Digits: getString(json, "last4_digits", ""),
    expiryMonth: getString(json, "expiry_month", ""),
    expiryYear: getString(json, "expiry_year", ""),
    cardToken: getString(json, "card_token", ""),
    cardHolderName: getOptionString(json, "card_holder_name"),
    nickname: getString(json, "nick_name", ""),
    isClickToPayCard: false,
    cardBin: getString(json, "card_isin", ""),
  }
}

let getCardDetails = (dict, str) => {
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.object)
  ->Option.map(cardJsonToCustomerCard)
  ->Option.getOr(defaultCardDetails)
}

let getAddressDetails = (dict, str) => {
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.object)
  ->Option.map(json => {
    line1: Some(getString(json, "line1", "")),
    line2: Some(getString(json, "line2", "")),
    line3: Some(getString(json, "line3", "")),
    city: Some(getString(json, "city", "")),
    state: Some(getString(json, "state", "")),
    country: Some(getString(json, "country", "")),
    zip: Some(getString(json, "zip", "")),
  })
  ->Option.getOr(defaultAddressDetails)
}

let getBillingAddressPaymentMethod = (dict, str) =>
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.object)
  ->Option.map(json => {address: getAddressDetails(json, "address")})
  ->Option.getOr(defaultDisplayBillingDetails)

let getPaymentMethodType = dict => {
  dict->Dict.get("payment_method_type")->Option.flatMap(JSON.Decode.string)
}

let getBankRedirectDict = dict =>
  dict->getDictFromDict("payment_method_data")->getDictFromDict("bank_redirect")

let getBank = dict => {
  {
    mask: dict
    ->getDictFromDict("bank")
    ->getString("mask", ""),
  }
}

let getBankRedirect = dict => {
  let bankRedirectDict = dict->getBankRedirectDict
  {
    bankName: bankRedirectDict->getString("bank_name", ""),
    accountHolderName: bankRedirectDict->getString("account_holder_name", ""),
    mask: bankRedirectDict->getString("mask", ""),
  }
}

// --- clientList (`fetchClientList`) customer_payment_methods decoder ---
//
// clientList's customer_payment_methods entries nest card details under
// `payment_method_data.card` (not a sibling `card` key), and lack
// `payment_method_id`/`customer_id`/`payment_method_issuer`/`bank`/`billing`
// entirely — known, accepted gaps (see migration plan), all defaulted the
// same way the old decoder already defaults them when the key is absent.
let getCustomerCardDetailsFromPaymentMethodData = dict => {
  dict
  ->getDictFromDict("payment_method_data")
  ->getDictFromDict("card")
  ->cardJsonToCustomerCard
}

let itemToCustomerObjMapperFromClientList = clientListDict => {
  let customerArr = clientListDict->getArray("customer_payment_methods")
  let intentDataDict = clientListDict->getDictFromDict("intent_data")

  let isGuestCustomer = intentDataDict->getBool("is_guest_customer", false)
  let customerId = intentDataDict->getString("customer_id", "")

  let customerPaymentMethods =
    customerArr
    ->Belt.Array.keepMap(JSON.Decode.object)
    ->Array.map(dict => {
      {
        paymentToken: getString(dict, "payment_token", ""),
        customerId,
        paymentMethod: getString(dict, "payment_method", ""),
        card: getCustomerCardDetailsFromPaymentMethodData(dict),
        paymentMethodType: getPaymentMethodType(dict),
        defaultPaymentMethodSet: getBool(dict, "default_payment_method_set", false),
        requiresCvv: getBool(dict, "requires_cvv", true),
        lastUsedAt: getString(dict, "last_used_at", ""),
        bank: {mask: ""},
        bankRedirect: dict->getBankRedirect,
        recurringEnabled: getBool(dict, "recurring_enabled", false),
        billing: defaultDisplayBillingDetails,
      }
    })

  (customerPaymentMethods, isGuestCustomer)
}

let createCustomerObjArrFromClientList = (dict, key) => {
  let clientListDict =
    dict
    ->Dict.get(key)
    ->Option.flatMap(JSON.Decode.object)
    ->Option.getOr(Dict.make())
  let (customerPaymentMethods, isGuestCustomer) =
    clientListDict->itemToCustomerObjMapperFromClientList
  LoadedSavedCards(customerPaymentMethods, isGuestCustomer)
}

let getCustomerMethods = (dict, str) => {
  let customerArr = dict->Dict.get(str)->Option.flatMap(JSON.Decode.array)->Option.getOr([])

  if customerArr->Array.length !== 0 {
    let customerPaymentMethods =
      customerArr
      ->Belt.Array.keepMap(JSON.Decode.object)
      ->Array.map(json => {
        {
          paymentToken: getString(json, "payment_token", ""),
          customerId: getString(json, "customer_id", ""),
          paymentMethod: getString(json, "payment_method", ""),
          card: getCardDetails(json, "card"),
          paymentMethodType: getPaymentMethodType(dict),
          defaultPaymentMethodSet: getBool(dict, "default_payment_method_set", false),
          requiresCvv: getBool(dict, "requires_cvv", true),
          lastUsedAt: getString(dict, "last_used_at", ""),
          bank: dict->getBank,
          bankRedirect: json->getBankRedirect,
          recurringEnabled: getBool(dict, "recurring_enabled", false),
          billing: getBillingAddressPaymentMethod(json, "billing"),
        }
      })
    LoadedSavedCards(customerPaymentMethods, false)
  } else {
    LoadingSavedCards
  }
}

let getCustomMethodNames = (dict, str) => {
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.array)
  ->Option.getOr([])
  ->Belt.Array.keepMap(JSON.Decode.object)
  ->Array.map(json => {
    paymentMethodName: getString(json, "paymentMethodName", ""),
    aliasName: getString(json, "aliasName", ""),
  })
}

let getBillingAddress = (dict, str, logger) => {
  dict
  ->Dict.get(str)
  ->Option.flatMap(JSON.Decode.object)
  ->Option.map(json => {
    unknownKeysWarning(
      ["isUseBillingAddress", "usePrefilledValues"],
      json,
      "options.billingAddress",
    )

    {
      isUseBillingAddress: getBoolWithWarning(json, "isUseBillingAddress", false, ~logger),
      usePrefilledValues: getWarningString(
        json,
        "usePrefilledValues",
        "auto",
        ~logger,
      )->getShowType("options.billingAddress.usePrefilledValues"),
    }
  })
  ->Option.getOr(defaultBillingAddress)
}

let getConfirmParams = dict => {
  open ConfirmType
  {
    return_url: dict->getString("return_url", ""),
    publishableKey: dict->getString("publishableKey", ""),
    redirect: dict->getString("redirect", "if_required"),
  }
}

let getSdkHandleConfirmPaymentProps = dict => {
  handleConfirm: dict->getBool("handleConfirm", false),
  buttonText: ?(dict->getOptionString("buttonText")),
  confirmParams: dict->getDictFromDict("confirmParams")->getConfirmParams,
}

let getSdkHandleSavePaymentProps = dict => {
  handleSave: dict->getBool("handleSave", false),
  buttonText: ?(dict->getOptionString("buttonText")),
  confirmParams: dict->getDictFromDict("confirmParams")->getConfirmParams,
}

let allowedPaymentElementOptions = [
  "defaultValues",
  "business",
  "layout",
  "paymentMethodOrder",
  "allowedPaymentMethods",
  "customerPaymentMethods",
  "fields",
  "readOnly",
  "terms",
  "wallets",
  "displaySavedPaymentMethodsCheckbox",
  "displaySavedPaymentMethods",
  "savedPaymentMethodsCheckboxCheckedByDefault",
  "sdkHandleOneClickConfirmPayment",
  "sdkHandleConfirmPayment",
  "sdkHandleSavePayment",
  "paymentMethodsHeaderText",
  "savedPaymentMethodsHeaderText",
  "hideExpiredPaymentMethods",
  "branding",
  "displayDefaultSavedPaymentIcon",
  "hideCardNicknameField",
  "displayBillingDetails",
  "customMessageForCardTerms",
  "showShortSurchargeMessage",
  "paymentMethodsConfig",
  "alwaysSendCustomerAcceptance",
  "redirectionInfo",
  "appearance",
  "enableProgressiveLoading",
]

let fieldsToExcludeFromMasking = ["layout", "wallets", "paymentMethodsConfig", "terms"]

let overrideFieldsToExcludeFromMasking = [
  "wallets.walletReturnUrl",
  "paymentMethodsConfig.paymentMethodTypes.message.value",
]

let normalizePath = path => path->String.replaceRegExp(%re("/\[(\d+)\]/g"), "")

let isPathStartsWithPattern = (normalizedPath, normalizedPattern) =>
  normalizedPath == normalizedPattern || normalizedPath->String.startsWith(normalizedPattern ++ ".")

let shouldMaskField = path => {
  let normalizedPath = normalizePath(path)
  let isOverridden = overrideFieldsToExcludeFromMasking->Array.includes(normalizedPath)
  let isExcluded =
    fieldsToExcludeFromMasking->Array.some(pattern =>
      isPathStartsWithPattern(normalizedPath, normalizePath(pattern))
    )
  isOverridden || !isExcluded
}

let sanitizePaymentElementOptions = dict => {
  dict
  ->JSON.Encode.object
  ->Utils.maskStringValuesInJson(~value=_, ~currentPath="", ~depth=0, ~shouldMaskField)
  ->getDictFromJson
}

let sanitizePreloadSdkParms = dict => {
  dict
  ->JSON.Encode.object
  ->Utils.maskStringValuesInJson(~value=_, ~currentPath="", ~depth=0, ~shouldMaskField=_ => true)
  ->getDictFromJson
}

let itemToObjMapper = (dict, logger: HyperLoggerTypes.loggerMake) => {
  unknownKeysWarning(allowedPaymentElementOptions, dict, "options")

  logger.setLogInfo(
    ~value=dict->sanitizePaymentElementOptions->JSON.Encode.object->JSON.stringify,
    ~eventName=PAYMENT_ELEMENT_OPTIONS,
    ~logType=INFO,
  )

  {
    defaultValues: getDefaultValues(dict, "defaultValues", logger),
    business: getBusiness(dict, "business", logger),
    layout: getLayout(dict, "layout", logger),
    customerPaymentMethods: getCustomerMethods(dict, "customerPaymentMethods"),
    paymentMethodOrder: getOptionalStrArray(dict, "paymentMethodOrder"),
    allowedPaymentMethods: getAllowedPaymentMethods(dict),
    subscriptionEvents: SubscriptionEventTypes.getSubscriptionEvents(dict, "subscriptionEvents"),
    fields: getFields(dict, "fields", logger),
    branding: getWarningString(dict, "branding", "auto", ~logger)->getShowType("options.branding"),
    displaySavedPaymentMethodsCheckbox: getBoolWithWarning(
      dict,
      "displaySavedPaymentMethodsCheckbox",
      true,
      ~logger,
    ),
    displaySavedPaymentMethods: getBoolWithWarning(
      dict,
      "displaySavedPaymentMethods",
      true,
      ~logger,
    ),
    savedPaymentMethodsCheckboxCheckedByDefault: getBoolWithWarning(
      dict,
      "savedPaymentMethodsCheckboxCheckedByDefault",
      defaultOptions.savedPaymentMethodsCheckboxCheckedByDefault,
      ~logger,
    ),
    readOnly: getBoolWithWarning(dict, "readOnly", false, ~logger),
    terms: getTerms(dict, "terms", logger),
    wallets: getWallets(dict, "wallets", logger),
    customMethodNames: getCustomMethodNames(dict, "customMethodNames"),
    payButtonStyle: getStyle(dict, "payButtonStyle", logger),
    billingAddress: getBillingAddress(dict, "billingAddress", logger),
    sdkHandleConfirmPayment: dict
    ->getDictFromDict("sdkHandleConfirmPayment")
    ->getSdkHandleConfirmPaymentProps,
    sdkHandleSavePayment: dict
    ->getDictFromDict("sdkHandleSavePayment")
    ->getSdkHandleSavePaymentProps,
    paymentMethodsHeaderText: ?getOptionString(dict, "paymentMethodsHeaderText"),
    savedPaymentMethodsHeaderText: ?getOptionString(dict, "savedPaymentMethodsHeaderText"),
    hideExpiredPaymentMethods: getBool(dict, "hideExpiredPaymentMethods", false),
    displayDefaultSavedPaymentIcon: getBool(dict, "displayDefaultSavedPaymentIcon", true),
    hideCardNicknameField: getBool(dict, "hideCardNicknameField", false),
    displayBillingDetails: getBool(dict, "displayBillingDetails", false),
    customMessageForCardTerms: getString(dict, "customMessageForCardTerms", ""),
    showShortSurchargeMessage: getBool(dict, "showShortSurchargeMessage", false),
    paymentMethodsConfig: getPaymentMethodsConfig(dict, "paymentMethodsConfig", logger),
    alwaysSendCustomerAcceptance: getBool(dict, "alwaysSendCustomerAcceptance", false),
    redirectionInfo: getRedirectionInfo(dict, "redirectionInfo", logger),
    appearance: getJsonObjectFromDict(dict, "appearance"),
    enableProgressiveLoading: getBool(
      dict,
      "enableProgressiveLoading",
      defaultOptions.enableProgressiveLoading,
    ),
  }
}

type loadType = Loading | Loaded(JSON.t) | SemiLoaded | LoadError(JSON.t)

let getIsStoredPaymentMethodHasName = (savedMethod: customerMethods) => {
  savedMethod.card.cardHolderName->Option.getOr("")->String.length > 0
}

let itemToPayerDetailsObjectMapper = dict => {
  email: dict->Dict.get("email_address")->Option.flatMap(JSON.Decode.string),
  phone: dict
  ->Dict.get("phone")
  ->Option.flatMap(JSON.Decode.object)
  ->Option.flatMap(Dict.get(_, "phone_number"))
  ->Option.flatMap(JSON.Decode.object)
  ->Option.flatMap(Dict.get(_, "national_number"))
  ->Option.flatMap(JSON.Decode.string),
}

let convertClickToPayCardToCustomerMethod = (
  clickToPayCard: ClickToPayHelpers.clickToPayCard,
  clickToPayProvider,
): customerMethods => {
  let cardScheme = switch clickToPayProvider {
  | ClickToPayHelpers.VISA =>
    Some(
      Some(clickToPayCard.paymentCardDescriptor)
      ->Option.getOr("")
      ->String.toLowerCase === "mastercard"
        ? "Mastercard"
        : "Visa",
    )
  | ClickToPayHelpers.MASTERCARD =>
    Some(
      switch clickToPayCard.paymentCardDescriptor->String.toLowerCase {
      | "amex" => "AmericanExpress"
      | "mastercard" => "Mastercard"
      | "visa" => "Visa"
      | "discover" => "Discover"
      | other =>
        other
        ->String.charAt(0)
        ->String.toUpperCase
        ->String.concat(other->String.sliceToEnd(~start=1)->String.toLowerCase)
      },
    )
  | ClickToPayHelpers.NONE => None
  }
  {
    paymentToken: clickToPayCard.srcDigitalCardId,
    customerId: "", // Empty as Click to Pay doesn't provide this
    paymentMethod: "card",
    card: {
      scheme: cardScheme,
      last4Digits: clickToPayCard.panLastFour,
      expiryMonth: clickToPayCard.panExpirationMonth,
      expiryYear: clickToPayCard.panExpirationYear,
      cardToken: clickToPayCard.srcDigitalCardId,
      cardHolderName: None,
      nickname: Some(clickToPayCard.digitalCardData.descriptorName)->Option.getOr(""),
      isClickToPayCard: true,
      cardBin: "",
    },
    paymentMethodType: Some("click_to_pay"),
    defaultPaymentMethodSet: false, // Default to false as Click to Pay doesn't provide this
    requiresCvv: false, // Click to Pay handles CVV internally
    lastUsedAt: Js.Date.make()->Js.Date.toISOString, // Current timestamp as Click to Pay doesn't provide this
    bank: {
      mask: "", // Just use the mask field that exists in the type
    },
    bankRedirect: {
      bankName: "",
      accountHolderName: "",
      mask: "",
    },
    recurringEnabled: true, // Since Click to Pay cards can be used for recurring payments
    billing: defaultDisplayBillingDetails,
  }
}

// Compare backend method/type pairs before they become rendered identifiers.
// None preserves the backend list; Some([]) explicitly excludes every method.
let isPaymentMethodAllowed = (
  allowedPaymentMethods: option<array<allowedPaymentMethod>>,
  ~paymentMethod,
  ~paymentMethodType,
) =>
  allowedPaymentMethods->Option.mapOr(true, methods =>
    methods->Array.some(method =>
      method.paymentMethod === paymentMethod &&
      method.paymentMethodTypes->Option.mapOr(true, types =>
        types->Array.some(type_ => paymentMethodType === Some(type_.paymentMethodType))
      )
    )
  )
