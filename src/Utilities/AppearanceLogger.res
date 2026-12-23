let maxStringLength = 300
let maxValueLength = 8000

let embeddedDataPattern = /data:([\w.+-]+\/[\w.+-]+)[;,][^"')\s]*/gi

let queryStringPattern = /((?:https?:)?\/\/fonts\.googleapis\.com\/[^"'()\s]*)|\?[^"')\s]*/gi

let removeQueryStrings = str => str->String.replaceRegExp(queryStringPattern, "$1")

let truncate = (str, ~maxLength) =>
  str->String.length > maxLength ? `${str->String.slice(~start=0, ~end=maxLength)}...` : str

let rec shortenStrings = (json: JSON.t): JSON.t =>
  switch json {
  | String(str) =>
    str
    ->String.replaceRegExp(embeddedDataPattern, "data:$1...")
    ->removeQueryStrings
    ->truncate(~maxLength=maxStringLength)
    ->JSON.Encode.string
  | Array(items) => items->Array.map(shortenStrings)->JSON.Encode.array
  | Object(dict) => dict->Dict.mapValues(shortenStrings)->JSON.Encode.object
  | other => other
  }

let getLogValue = (options: Dict.t<JSON.t>, ~trigger) => {
  let styling =
    ["appearance", "fonts"]->Array.filterMap(key =>
      options->Dict.get(key)->Option.map(value => (key, value->shortenStrings))
    )
  if styling->Array.length === 0 {
    None
  } else {
    let toLogValue = fields =>
      [("trigger", trigger->JSON.Encode.string)]
      ->Array.concat(fields)
      ->CommonUtils.getJsonStringFromArrayOfJson
    let value = styling->toLogValue
    value->String.length <= maxValueLength
      ? Some(value)
      : Some(
          [
            ("isTruncated", true->JSON.Encode.bool),
            (
              "preview",
              styling
              ->CommonUtils.getJsonStringFromArrayOfJson
              ->truncate(~maxLength=maxValueLength)
              ->JSON.Encode.string,
            ),
          ]->toLogValue,
        )
  }
}

let make = (~logger: HyperLoggerTypes.loggerMake) => {
  let lastLogged = Dict.make()
  (options: Dict.t<JSON.t>, ~trigger) =>
    try {
      let changed =
        ["appearance", "fonts"]->Array.filterMap(key =>
          options
          ->Dict.get(key)
          ->Option.flatMap(value => {
            let serialized = value->JSON.stringify
            if lastLogged->Dict.get(key) === Some(serialized) {
              None
            } else {
              lastLogged->Dict.set(key, serialized)
              Some((key, value))
            }
          })
        )
      changed
      ->Dict.fromArray
      ->getLogValue(~trigger)
      ->Option.forEach(value =>
        logger.setLogInfo(~value, ~eventName=APPEARANCE_PROVIDED, ~logCategory=MERCHANT_EVENT)
      )
    } catch {
    | _ => ()
    }
}
