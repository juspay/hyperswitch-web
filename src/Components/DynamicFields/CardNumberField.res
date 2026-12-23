open SuperpositionTypes

@react.component
let make = (~fieldConfig: fieldConfig) => {
  let fieldRef = React.useRef(Nullable.null)
  let {localeString} = Jotai.useAtomValue(JotaiAtoms.configAtom)
  let {label, placeholder} = DynamicFieldsUtils.resolveFieldTexts(
    ~field=fieldConfig,
    ~localeObject=localeString,
  )
  let autocomplete = fieldConfig.htmlAutocompleteAttribute
  let configValidate = DynamicFieldsUtils.resolveValidator(
    ~field=fieldConfig,
    ~localeObject=localeString,
  )

  let {input, meta} = ReactFinalForm.useField(
    fieldConfig.confirmRequestWritePath,
    ~config={validate: configValidate},
  )
  let cardNumber = input.value->Option.getOr("")
  let cardBrand = cardNumber->CardUtils.getCardBrand
  let cardType = cardBrand->CardUtils.getCardType

  let onChange = ev => {
    let clearValue =
      ReactEvent.Form.target(ev)["value"]
      ->CardUtils.formatCardNumber(cardType)
      ->CardValidations.clearSpaces
    input.onChange(clearValue)
  }

  let showError = (meta.touched || meta.submitFailed) && !meta.active
  let isValid = showError ? Some(meta.valid) : None
  let errorString = showError && meta.invalid ? meta.error->Option.getOr("") : ""

  <PaymentInputField
    fieldName=label
    name={DynamicFieldsUtils.getFieldTestId(fieldConfig.confirmRequestWritePath)}
    value={cardNumber->CardUtils.formatCardNumber(cardType)}
    onChange
    onBlur={_ev => input.onBlur()}
    onFocus={_ev => input.onFocus()}
    isValid
    errorString
    placeholder
    inputRef={fieldRef}
    type_="tel"
    maxLength={cardBrand->CardUtils.getMaxLength}
    ?autocomplete
  />
}
