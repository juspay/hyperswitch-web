let textContent = (message: PaymentMessageTypes.message) =>
  message.value
  ->Utils.getOptionalArr
  ->Array.map(segment =>
    switch segment {
    | Text(text) | Action({text}) => text
    }
  )
  ->Array.joinWith("")

let hasContent = (message: PaymentMessageTypes.message) =>
  message.value
  ->Utils.getOptionalArr
  ->Array.some(segment =>
    switch segment {
    | Text(text) => text->String.trim->String.length > 0
    | Action(_) => true
    }
  )

let hasActions = (message: PaymentMessageTypes.message) =>
  message.value
  ->Utils.getOptionalArr
  ->Array.some(segment =>
    switch segment {
    | Action(_) => true
    | Text(_) => false
    }
  )

@react.component
let make = (
  ~message: PaymentMessageTypes.message,
  ~paymentMethod,
  ~paymentMethodType,
  ~trimText=false,
) => {
  let {themeObj} = Jotai.useAtomValue(JotaiAtoms.configAtom)
  let {parentURL} = Jotai.useAtomValue(JotaiAtoms.keys)
  let showPlainText = trimText && !hasActions(message)
  <>
    <RenderIf condition=showPlainText> {message->textContent->String.trim->React.string} </RenderIf>
    <RenderIf condition={!showPlainText}>
      {message.value
      ->Utils.getOptionalArr
      ->Array.mapWithIndex((segment, key) =>
        switch segment {
        | Text(text) => React.string(text)
        | Action({text, style, index}) =>
          let style = PaymentMessageUtils.mergeStyles(message.elementStyles.action, style)
          <button
            key={key->Int.toString}
            type_="button"
            className="cursor-pointer underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2"
            style={
              color: style.color->Option.getOr(themeObj.colorPrimary),
              fontSize: style.fontSize->Option.mapOr("inherit", size =>
                `${size->Float.toString}px`
              ),
              fontWeight: style.fontWeight->Option.getOr("inherit"),
              fontStyle: style.fontStyle->Option.getOr("inherit"),
              textDecoration: style.textDecoration->Option.getOr("underline"),
              textAlign: "inherit",
            }
            onKeyDown={event => event->ReactEvent.Keyboard.stopPropagation}
            onClick={event => {
              event->ReactEvent.Mouse.preventDefault
              event->ReactEvent.Mouse.stopPropagation
              Utils.messageParentWindow(
                [
                  (
                    "paymentMessageAction",
                    [
                      ("paymentMethod", paymentMethod->JSON.Encode.string),
                      ("paymentMethodType", paymentMethodType->JSON.Encode.string),
                      ("index", index->JSON.Encode.int),
                    ]->Utils.getJsonFromArrayOfJson,
                  ),
                ],
                ~targetOrigin=parentURL,
              )
            }}
          >
            {React.string(text)}
          </button>
        }
      )
      ->React.array}
    </RenderIf>
  </>
}
