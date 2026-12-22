open SuperpositionTypes

module CardExpiryInput = {
  @react.component
  let make = (~monthField: fieldConfig, ~yearField: fieldConfig) => {
    let fieldRef = React.useRef(Nullable.null)
    let {localeString} = Jotai.useAtomValue(JotaiAtoms.configAtom)
    let {label, placeholder} = DynamicFieldsUtils.resolveFieldTexts(
      ~field=monthField,
      ~localeObject=localeString,
    )

    // TODO: Replace with shared-code's Validation.CardExpiry once it is aligned with these messages
    // (it reports incomplete and past expiries with one message today).
    let expiryRef = React.useRef("")
    let validate = _ => {
      let expiry = expiryRef.current
      if expiry === "" {
        monthField.isRequired ? Some(localeString.cardExpiryDateEmptyText) : None
      } else if !CardUtils.isExpiryComplete(expiry) {
        Some(localeString.inCompleteExpiryErrorText)
      } else if !CardUtils.getExpiryValidity(expiry) {
        Some(localeString.pastExpiryErrorText)
      } else {
        None
      }
    }

    let {input: monthInput, meta} = ReactFinalForm.useField(
      monthField.confirmRequestWritePath,
      ~config={validate: validate},
    )
    let {input: yearInput} = ReactFinalForm.useField(yearField.confirmRequestWritePath)

    let (cardExpiry, setCardExpiry) = React.useState(_ => {
      let month = monthInput.value->Option.getOr("")
      let year = yearInput.value->Option.getOr("")->CardUtils.formatExpiryToTwoDigit
      `${month}${year}`->CardValidations.formatCardExpiryNumber
    })
    expiryRef.current = cardExpiry

    let onChange = ev => {
      let expiry = ReactEvent.Form.target(ev)["value"]->CardValidations.formatCardExpiryNumber
      let (month, year) = CardUtils.getExpiryDates(expiry)
      expiryRef.current = expiry
      setCardExpiry(_ => expiry)
      monthInput.onChange(month)
      yearInput.onChange(CardUtils.isExpiryComplete(expiry) ? year : "")
    }

    let handleBlur = _ev => {
      monthInput.onBlur()
      yearInput.onBlur()
    }

    let handleFocus = _ev => {
      monthInput.onFocus()
      yearInput.onFocus()
    }

    let showError = (meta.touched || meta.submitFailed) && !meta.active
    let isValid = showError ? Some(meta.valid) : None
    let errorString = showError && meta.invalid ? meta.error->Option.getOr("") : ""

    <PaymentInputField
      fieldName=label
      name={DynamicFieldsUtils.getFieldTestId(monthField.confirmRequestWritePath)}
      value=cardExpiry
      onChange
      onBlur=handleBlur
      onFocus=handleFocus
      isValid
      errorString
      placeholder
      inputRef={fieldRef}
      type_="tel"
      maxLength=7
      autocomplete=?monthField.htmlAutocompleteAttribute
    />
  }
}

@react.component
let make = (~fieldConfig: fieldConfig, ~allFields: array<fieldConfig>) => {
  let findField = fieldRenderType =>
    DynamicFieldsUtils.findFieldByRenderType(~allFields, ~fieldRenderType)

  switch fieldConfig.fieldRenderType {
  | CardExpiryMonth =>
    switch findField(CardExpiryYear) {
    | Some(yearField) => <CardExpiryInput monthField=fieldConfig yearField />
    | None => <GenericInputField fieldConfig />
    }
  | CardExpiryYear =>
    switch findField(CardExpiryMonth) {
    | Some(_) => React.null
    | None => <GenericInputField fieldConfig />
    }
  | _ => <GenericInputField fieldConfig />
  }
}
