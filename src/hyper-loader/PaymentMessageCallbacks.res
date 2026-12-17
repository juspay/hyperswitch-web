open Utils

type callback = {
  paymentMethod: string,
  paymentMethodType: string,
  index: int,
  onClick: unit => unit,
}

external toCallback: JSON.t => unit => unit = "%identity"

let serializeSegment = (item, index, paymentMethod, paymentMethodType, nextCallbacks) => {
  switch item->JSON.Decode.string {
  | Some(text) => [("text", text->JSON.Encode.string)]->getJsonFromArrayOfJson
  | None =>
    let action = item->getDictFromJson->getDictFromDict("options")
    switch (action->getOptionString("label"), action->Dict.get("onClick")) {
    | (Some(text), Some(onClick)) if onClick->typeof === #function =>
      nextCallbacks
      ->Array.push({paymentMethod, paymentMethodType, index, onClick: toCallback(onClick)})
      ->ignore
      [
        ("text", text->JSON.Encode.string),
        ("tappable", true->JSON.Encode.bool),
        ("style", action->PaymentMessageUtils.readOptionalStyle("style")->Identity.anyTypeToJson),
      ]->getJsonFromArrayOfJson
    | _ => JSON.Encode.null
    }
  }
}

let serializeMessage = (json, paymentMethod, paymentMethodType, nextCallbacks) => {
  let dict = json->getDictFromJson->Dict.copy
  dict
  ->getOptionalDict("message")
  ->Option.forEach(message => {
    let message = message->Dict.copy
    message
    ->getOptionalArrayFromDict("value")
    ->Option.forEach(items => {
      let value =
        items
        ->Array.filter(item => item->JSON.Decode.string !== Some(""))
        ->Array.mapWithIndex(
          (item, index) =>
            serializeSegment(item, index, paymentMethod, paymentMethodType, nextCallbacks),
        )
      message->Dict.set("value", value->JSON.Encode.array)
    })
    message
    ->getOptionalDict("elementStyles")
    ->Option.forEach(styles => {
      message->Dict.set(
        "elementStyles",
        [
          (
            "action",
            styles->PaymentMessageUtils.readOptionalStyle("action")->Identity.anyTypeToJson,
          ),
        ]->getJsonFromArrayOfJson,
      )
    })
    dict->Dict.set("message", message->JSON.Encode.object)
  })
  dict
}

let serializeConfig = (method, nextCallbacks) => {
  let paymentMethod = method->getDictFromJson->getString("paymentMethod", "")
  let dict = serializeMessage(method, paymentMethod, "", nextCallbacks)
  dict
  ->getOptionalArrayFromDict("paymentMethodTypes")
  ->Option.forEach(types => {
    dict->Dict.set(
      "paymentMethodTypes",
      types
      ->Array.map(typeConfig => {
        let paymentMethodType = typeConfig->getDictFromJson->getString("paymentMethodType", "")
        serializeMessage(
          typeConfig,
          paymentMethod,
          paymentMethodType,
          nextCallbacks,
        )->JSON.Encode.object
      })
      ->JSON.Encode.array,
    )
  })
  dict->JSON.Encode.object
}

let normalize = (options, callbacks: ref<array<callback>>) => {
  let optionsDict = options->getDictFromJson
  switch optionsDict->Dict.get("paymentMethodsConfig") {
  | None => options
  | Some(config) =>
    let nextCallbacks = []
    let hasMessageParts = json =>
      json
      ->getDictFromJson
      ->getDictFromDict("message")
      ->getOptionalArrayFromDict("value")
      ->Option.isSome
    let normalized = switch config->JSON.Decode.array {
    | Some(methods)
      if methods->Array.some(method =>
        hasMessageParts(method) ||
        method->getDictFromJson->getArray("paymentMethodTypes")->Array.some(hasMessageParts)
      ) =>
      methods->Array.map(method => serializeConfig(method, nextCallbacks))->JSON.Encode.array
    | _ => config
    }
    callbacks := nextCallbacks
    if normalized === config {
      options
    } else {
      let optionsDict = optionsDict->Dict.copy
      optionsDict->Dict.set("paymentMethodsConfig", normalized)
      optionsDict->JSON.Encode.object
    }
  }
}

let dispatch = (callbacks: array<callback>, action) => {
  let dict = action->getDictFromJson
  switch (
    dict->getOptionString("paymentMethod"),
    dict->getOptionString("paymentMethodType"),
    dict->Dict.get("index")->Option.flatMap(JSON.Decode.float),
  ) {
  | (Some(paymentMethod), Some(paymentMethodType), Some(index)) =>
    callbacks
    ->Array.find(callback =>
      callback.paymentMethod === paymentMethod &&
      callback.paymentMethodType === paymentMethodType &&
      callback.index->Int.toFloat === index
    )
    ->Option.forEach(callback => callback.onClick())
  | _ => ()
  }
}
