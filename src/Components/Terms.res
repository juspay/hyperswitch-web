@react.component
let make = (~styles: JsxDOMStyle.t={}, ~paymentMethod, ~paymentMethodType) => {
  open JotaiAtoms
  let {localeString, themeObj} = Jotai.useAtomValue(configAtom)
  let {
    customMessageForCardTerms,
    business,
    terms,
    alwaysSendCustomerAcceptance,
  } = Jotai.useAtomValue(optionAtom)
  let {payment_type: paymentType} = Jotai.useAtomValue(PaymentUtils.paymentMethodListValue)
  let cardTermsValue =
    customMessageForCardTerms != ""
      ? customMessageForCardTerms
      : localeString.cardTerms(business.name)

  let paymentMethodTermsDefaults = switch paymentMethod {
  | "bank_debit" =>
    switch paymentMethodType {
    | "sepa" => (localeString.sepaDebitTerms(business.name), terms.sepaDebit)
    | "becs" => (localeString.becsDebitTerms, terms.auBecsDebit)
    | "ach" => (localeString.achBankDebitTerms(business.name), terms.usBankAccount)
    | _ => ("", Never)
    }
  | "card" =>
    switch paymentType {
    | NEW_MANDATE | SETUP_MANDATE => (cardTermsValue, terms.card)
    | _ => alwaysSendCustomerAcceptance ? (cardTermsValue, terms.card) : ("", Never)
    }
  | _ => ("", Never)
  }

  let {
    message: customMessageConfig,
    paymentMethodType: messagePaymentMethodType,
  } = CustomPaymentMethodsConfig.useCustomPaymentMethodConfigs(~paymentMethod, ~paymentMethodType)

  let (termsContent, showTerm) = switch customMessageConfig->PaymentMessageUtils.displayModeOf {
  | #default_sdk_message =>
    let (text, showTerm) = paymentMethodTermsDefaults
    (React.string(text), showTerm)
  | #custom_message => (
      <PaymentMethodMessage
        message=customMessageConfig
        paymentMethod
        paymentMethodType=messagePaymentMethodType
        trimText=true
      />,
      customMessageConfig->PaymentMethodMessage.hasContent ? Always : Never,
    )
  | #hidden => (React.null, Never)
  }

  <RenderIf condition={showTerm == Auto || showTerm == Always}>
    <div
      className="TermsTextLabel opacity-50 text-xs mb-2 text-left"
      style={...styles, color: themeObj.colorText}
    >
      {termsContent}
    </div>
  </RenderIf>
}
