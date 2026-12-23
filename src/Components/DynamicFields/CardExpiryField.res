open SuperpositionTypes

// shared-code's useField binding types validate as one-argument; final-form also passes allValues.
type fieldConfigWithAllValues = {validate: (option<string>, Dict.t<JSON.t>) => option<string>}

@module("react-final-form")
external useFieldWithAllValues: (
  string,
  ~config: fieldConfigWithAllValues,
) => ReactFinalForm.Field.fieldProps = "useField"

module CardExpiryInput = {
  @react.component
  let make = (~monthField: fieldConfig, ~yearField: fieldConfig) => {
    let fieldRef = React.useRef(Nullable.null)
    let {localeString} = Jotai.useAtomValue(JotaiAtoms.configAtom)
    let {label, placeholder} = DynamicFieldsUtils.resolveFieldTexts(
      ~field=monthField,
      ~localeObject=localeString,
    )

    let toExpiry = (month, year) =>
      `${month}${year->CardUtils.formatExpiryToTwoDigit}`->CardValidations.formatCardExpiryNumber

    // TODO: Replace with shared-code's Validation.CardExpiry once it is aligned with these messages
    // (it reports incomplete and past expiries with one message today).
    // Reads month/year from allValues rather than local state: final-form validates on change,
    // before the sync effect below has updated cardExpiry.
    let validate = (_, allValues) => {
      let getFormValue = (field: fieldConfig) =>
        allValues->CommonUtils.getStringAtPath(field.confirmRequestWritePath)->Option.getOr("")
      let expiry = toExpiry(getFormValue(monthField), getFormValue(yearField))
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

    let {input: monthInput, meta} = useFieldWithAllValues(
      monthField.confirmRequestWritePath,
      ~config={validate: validate},
    )
    let {input: yearInput} = ReactFinalForm.useField(yearField.confirmRequestWritePath)

    let formMonth = monthInput.value->Option.getOr("")
    let formYear = yearInput.value->Option.getOr("")

    let (cardExpiry, setCardExpiry) = React.useState(_ => toExpiry(formMonth, formYear))
    let expiryRef = React.useRef(cardExpiry)
    expiryRef.current = cardExpiry

    let toMonthYear = expiry => {
      let (month, year) = CardUtils.getExpiryDates(expiry)
      (month, CardUtils.isExpiryComplete(expiry) ? year : "")
    }

    React.useEffect(() => {
      if toMonthYear(expiryRef.current) != (formMonth, formYear) {
        let expiry = toExpiry(formMonth, formYear)
        expiryRef.current = expiry
        setCardExpiry(_ => expiry)
      }
      None
    }, (formMonth, formYear))

    let onChange = ev => {
      let expiry = ReactEvent.Form.target(ev)["value"]->CardValidations.formatCardExpiryNumber
      let (month, year) = toMonthYear(expiry)
      expiryRef.current = expiry
      setCardExpiry(_ => expiry)
      monthInput.onChange(month)
      yearInput.onChange(year)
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
