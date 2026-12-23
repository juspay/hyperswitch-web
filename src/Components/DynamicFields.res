module DynamicFieldsToRenderWrapper = {
  @react.component
  let make = (~children, ~index, ~isInside=true) => {
    let {themeObj} = Jotai.useAtomValue(JotaiAtoms.configAtom)

    <RenderIf condition={children != React.null}>
      <div
        key={`${isInside ? "inside" : "outside"}-billing-${index->Int.toString}`}
        className="flex flex-col w-full place-content-between"
        style={
          gridColumnGap: isInside ? "0px" : themeObj.spacingGridRow,
        }
      >
        {children}
      </div>
    </RenderIf>
  }
}

module FormBody = {
  open SuperpositionTypes

  @react.component
  let make = (
    ~formProps: ReactFinalForm.Form.formProps,
    ~formRef: React.ref<option<ReactFinalForm.Form.formMethods>>,
    ~languagePreferenceFields: array<fieldConfig>,
    ~missingRequiredFieldsFiltered: array<fieldConfig>,
    ~dynamicFieldsOutsideBilling: array<fieldConfig>,
    ~dynamicFieldsInsideBilling: array<fieldConfig>,
    ~allEmailFields: array<fieldConfig>,
    ~allCardHolderNameFields: array<fieldConfig>,
    ~paymentMethodType,
    ~setRequiredFieldsBody,
    ~syncEmitAddressAtoms,
  ) => {
    open DynamicFieldsUtils
    open JotaiAtoms

    let {config, themeObj, localeString} = Jotai.useAtomValue(configAtom)
    let setAreRequiredFieldsValid = Jotai.useSetAtom(areRequiredFieldsValid)
    let setAreRequiredFieldsEmpty = Jotai.useSetAtom(areRequiredFieldsEmpty)

    let isSpacedInnerLayout = config.appearance.innerLayout === Spaced
    let isRenderDynamicFieldsInsideBilling = dynamicFieldsInsideBilling->Array.length > 0
    let spacedStylesForBillingDetails = isSpacedInnerLayout ? "p-2" : "my-2"

    formRef.current = Some(formProps.form)

    ReactFinalForm.useFormStateHandler(
      ~onFormChange=values => {
        // RFF stores values as nested objects; flatten to dot-notation keys so they align with the confirm-payload merge.
        let flatValues = values->JSON.Encode.object->Utils.flattenObject(false)

        languagePreferenceFields->Array.forEach(field =>
          flatValues->Dict.set(
            field.confirmRequestWritePath,
            getComputedLanguagePreferenceValue(
              ~locale=config.locale,
              ~options=field.dropdownOptions->Option.getOr([]),
            )->JSON.Encode.string,
          )
        )

        setRequiredFieldsBody(_ => flatValues)
        syncEmitAddressAtoms(flatValues)

        let isEmpty = missingRequiredFieldsFiltered->Array.some(field => {
          switch flatValues->Dict.get(field.confirmRequestWritePath) {
          | None | Some(JSON.Null) => true
          | Some(JSON.String(str)) => str->String.trim === ""
          | Some(_) => false
          }
        })
        setAreRequiredFieldsEmpty(_ => isEmpty)
      },
      ~onValidationChange=isValid => {
        setAreRequiredFieldsValid(_ => isValid)
      },
      ~formProps,
    )

    <>
      {dynamicFieldsOutsideBilling
      ->DynamicFieldInput.groupFieldsByRow
      ->Array.mapWithIndex((row, rowIdx) => {
        <DynamicFieldsToRenderWrapper
          key={`outside-row-${rowIdx->Int.toString}`} index={rowIdx} isInside={false}
        >
          <DynamicFieldInput.makeRow
            items={row}
            allFields={missingRequiredFieldsFiltered}
            paymentMethodType
            globalEmailFields={allEmailFields}
            globalCardHolderNameFields={allCardHolderNameFields}
          />
        </DynamicFieldsToRenderWrapper>
      })
      ->React.array}
      <RenderIf condition={isRenderDynamicFieldsInsideBilling}>
        <div
          className={`billing-section ${spacedStylesForBillingDetails} w-full text-left`}
          style={
            border: {isSpacedInnerLayout ? `1px solid ${themeObj.borderColor}` : ""},
            borderRadius: {isSpacedInnerLayout ? themeObj.borderRadius : ""},
          }
        >
          <div
            className="billing-details-text"
            style={
              marginBottom: "5px",
              fontSize: themeObj.fontSizeLg,
              opacity: "0.6",
            }
          >
            {React.string(localeString.billingDetailsText)}
          </div>
          <div
            className="flex flex-col"
            style={
              gap: isSpacedInnerLayout ? themeObj.spacingGridRow : "",
            }
          >
            {dynamicFieldsInsideBilling
            ->DynamicFieldInput.groupFieldsByRow
            ->Array.mapWithIndex((row, rowIdx) => {
              <DynamicFieldsToRenderWrapper
                key={`inside-row-${rowIdx->Int.toString}`} index={rowIdx}
              >
                <DynamicFieldInput.makeRow
                  items={row}
                  allFields={dynamicFieldsInsideBilling}
                  paymentMethodType
                  globalEmailFields={allEmailFields}
                  globalCardHolderNameFields={allCardHolderNameFields}
                />
              </DynamicFieldsToRenderWrapper>
            })
            ->React.array}
          </div>
        </div>
      </RenderIf>
    </>
  }
}

@react.component
let make = (
  ~paymentMethod,
  ~paymentMethodType,
  ~setRequiredFieldsBody,
  ~isSavedCardFlow=false,
  ~savedMethod=PaymentType.defaultCustomerMethods,
  ~isBancontact=false,
  ~isSaveDetailsWithClickToPay=false,
  ~isDisableInfoElement=false,
  ~isSplitPaymentsEnabled=false,
) => {
  open DynamicFieldsUtils
  open Utils
  open JotaiAtoms
  open SuperpositionTypes

  let paymentMethodListValue = Jotai.useAtomValue(PaymentUtils.paymentMethodListValue)
  let {localeString} = Jotai.useAtomValue(configAtom)
  let {billingAddress, redirectionInfo, defaultValues} = Jotai.useAtomValue(optionAtom)
  let syncEmitAddressAtoms = DynamicFieldsUtils.useSyncEmitAddressAtoms()

  let intentData = paymentMethodListValue.intent_data.intentDataObject

  let (
    requiredFields,
    missingRequiredFields,
    superpositionInitialValues,
    resolutionContext,
  ) = DynamicFieldsUtils.useSuperpositionRequiredFields(~paymentMethod, ~paymentMethodType)
  let initialValues = React.useMemo(
    () => superpositionInitialValues,
    (
      intentData,
      paymentMethodType,
      billingAddress.isUseBillingAddress,
      billingAddress.usePrefilledValues,
    ),
  )

  React.useEffect(() => {
    setRequiredFieldsBody(prev => prev->filterByActiveFields(requiredFields))
    None
  }, [requiredFields])

  let missingRequiredFieldsFiltered = React.useMemo(() => {
    let firstEmailPath =
      missingRequiredFields
      ->Array.filter(fieldConfig => fieldConfig.fieldRenderType === Email)
      ->Array.get(0)
      ->Option.map(fieldConfig => fieldConfig.confirmRequestWritePath)

    let firstCardHolderNamePath =
      missingRequiredFields
      ->Array.filter(fieldConfig => fieldConfig.fieldRenderType === CardHolderName)
      ->Array.get(0)
      ->Option.map(fieldConfig => fieldConfig.confirmRequestWritePath)

    // remove fields that would render as React.null:
    //   - Card number / expiry for the card payment method, which the card collector iframe renders
    //   - Duplicate Email / CardHolderName fields (only the first path is rendered)
    //   - Dropdown fields with no options (would render React.null anyway)
    missingRequiredFields->Array.filter(field => {
      switch field.fieldRenderType {
      | CardNumber
      | CardExpiryMonth
      | CardExpiryYear =>
        paymentMethod !== "card"
      | Cvc
      | CardNetwork
      | LanguagePreference => false
      | Dropdown =>
        let options = field.dropdownOptions->Option.getOr([])
        options->Array.length > 0
      | Email => firstEmailPath === Some(field.confirmRequestWritePath)
      | CardHolderName => firstCardHolderNamePath === Some(field.confirmRequestWritePath)
      | _ => true
      }
    })
  }, (missingRequiredFields, paymentMethod))

  let initialValuesWithBillingDataOverride = React.useMemo(() => {
    DynamicFieldsUtils.applyBillingDetailsOverride(initialValues, defaultValues.billingDetails)
  }, (initialValues, defaultValues.billingDetails))

  let isInsideBillingField = (field: fieldConfig) =>
    field.fieldRenderType === Email ||
      (field.confirmRequestWritePath->String.startsWith(billingPrefix) &&
        !(paymentMethod == "card" && field.fieldRenderType === CardHolderName))

  // Fields that render as their own input. The expiry year doesn't when a month field exists: the
  // month renders the combined MM/YY input.
  let dynamicFieldsToRender = React.useMemo(() => {
    let hasCardExpiryMonth =
      missingRequiredFieldsFiltered->Array.some(field => field.fieldRenderType === CardExpiryMonth)
    missingRequiredFieldsFiltered->Array.filter(field =>
      !(hasCardExpiryMonth && field.fieldRenderType === CardExpiryYear)
    )
  }, [missingRequiredFieldsFiltered])

  let dynamicFieldsInsideBilling = React.useMemo(() => {
    dynamicFieldsToRender->Array.filter(field => isInsideBillingField(field))
  }, [dynamicFieldsToRender])

  let dynamicFieldsOutsideBilling = React.useMemo(() => {
    dynamicFieldsToRender->Array.filter(field => !isInsideBillingField(field))
  }, [dynamicFieldsToRender])

  let allEmailFields = React.useMemo(() => {
    missingRequiredFields->Array.filter(fieldConfig => fieldConfig.fieldRenderType === Email)
  }, [missingRequiredFields])

  let allCardHolderNameFields = React.useMemo(() => {
    missingRequiredFields->Array.filter(fieldConfig =>
      fieldConfig.fieldRenderType === CardHolderName
    )
  }, [missingRequiredFields])

  let languagePreferenceFields = React.useMemo(() => {
    requiredFields->Array.filter(fieldConfig => fieldConfig.fieldRenderType === LanguagePreference)
  }, [requiredFields])

  let formRef: React.ref<option<ReactFinalForm.Form.formMethods>> = React.useRef(None)

  let submitCallback = React.useCallback((ev: Window.event) => {
    let json = ev.data->safeParse
    let confirm = json->getDictFromJson->ConfirmType.itemToObjMapper
    if confirm.doSubmit {
      formRef.current->Option.forEach(form => form.submit())
    }
  }, [formRef])

  PaymentMessageHooks.useSubmitPaymentData(submitCallback)

  let saveDetailsCheckbox = CustomPaymentMethodsConfig.useSaveDetailsCheckbox(
    ~paymentMethod,
    ~paymentMethodType,
  )
  let isShowSaveDetailsCheckbox = !isSavedCardFlow && saveDetailsCheckbox.isShow

  let bottomElement = <InfoElement />
  let isInfoElementPresent = React.useMemo(() => {
    PaymentMethodsRecord.getPaymentMethodsFields(~localeString)
    ->Array.find(pm => pm.paymentMethodName === paymentMethodType)
    ->Option.map(pm => pm.fields->Array.includes(PaymentMethodsRecord.InfoElement))
    ->Option.getOr(false)
  }, [paymentMethodType])
  let isRenderInfoElement =
    !isSavedCardFlow &&
    isInfoElementPresent &&
    !isDisableInfoElement &&
    redirectionInfo === ShowRedirectionInfo

  let hasAnyField = missingRequiredFieldsFiltered->Array.length > 0
  let shouldRenderForm =
    hasAnyField || initialValuesWithBillingDataOverride->Dict.keysToArray->Array.length > 0
  let setAreRequiredFieldsValid = Jotai.useSetAtom(areRequiredFieldsValid)
  let setAreRequiredFieldsEmpty = Jotai.useSetAtom(areRequiredFieldsEmpty)

  React.useEffect(() => {
    if isSavedCardFlow || !hasAnyField {
      setAreRequiredFieldsValid(_ => true)
      setAreRequiredFieldsEmpty(_ => false)
    }
    None
  }, (isSavedCardFlow, hasAnyField))

  // When a form renders, FormBody's onFormChange fully replaces requiredFieldsBody, so switching
  // methods is handled automatically. When no form renders, FormBody is unmounted and nothing
  // overwrites the body, so we clear it here to avoid leaking the previous method's values.
  React.useEffect(() => {
    if !shouldRenderForm {
      setRequiredFieldsBody(_ => Dict.make())
    }
    None
  }, (paymentMethodType, shouldRenderForm))

  // Log which dynamic fields are being rendered for the current payment method.
  DynamicFieldsUtils.useLogDynamicFieldsRendered(
    ~fields=missingRequiredFieldsFiltered,
    ~paymentMethod,
    ~resolutionContext,
    ~isSavedCardFlow,
  )

  <>
    <RenderIf condition={!isSavedCardFlow && shouldRenderForm}>
      <ReactFinalForm.Form
        initialValues={Some(initialValuesWithBillingDataOverride)}
        onSubmit={_values => ()}
        render={formProps =>
          <FormBody
            formProps
            formRef
            languagePreferenceFields
            missingRequiredFieldsFiltered
            dynamicFieldsOutsideBilling
            dynamicFieldsInsideBilling
            allEmailFields
            allCardHolderNameFields
            paymentMethodType
            setRequiredFieldsBody
            syncEmitAddressAtoms
          />}
      />
    </RenderIf>
    <RenderIf condition={!isSavedCardFlow && (hasAnyField || isInfoElementPresent)}>
      <Surcharge paymentMethod paymentMethodType />
    </RenderIf>
    // Fields to collect: checkbox sits right below them, info element in a block after.
    <RenderIf condition={hasAnyField && isShowSaveDetailsCheckbox}>
      <SaveDetailsCheckbox
        isChecked={saveDetailsCheckbox.isChecked}
        setIsChecked={saveDetailsCheckbox.setIsChecked}
        paymentMethod
        paymentMethodType
        acceptance=?{saveDetailsCheckbox.acceptance}
      />
    </RenderIf>
    <RenderIf condition={isRenderInfoElement}>
      {!hasAnyField || isShowSaveDetailsCheckbox ? <Block bottomElement /> : bottomElement}
    </RenderIf>
    // No fields to collect: info element block first, checkbox below it.
    <RenderIf condition={!hasAnyField && isShowSaveDetailsCheckbox}>
      <SaveDetailsCheckbox
        isChecked={saveDetailsCheckbox.isChecked}
        setIsChecked={saveDetailsCheckbox.setIsChecked}
        paymentMethod
        paymentMethodType
        acceptance=?{saveDetailsCheckbox.acceptance}
      />
    </RenderIf>
  </>
}
