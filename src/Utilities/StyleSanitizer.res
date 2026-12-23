let allowedPseudos = [
  "active",
  "after",
  "any-link",
  "autofill",
  "backdrop",
  "before",
  "blank",
  "checked",
  "checkmark",
  "default",
  "defined",
  "dir",
  "disabled",
  "empty",
  "enabled",
  "end",
  "file-selector-button",
  "first-child",
  "first-letter",
  "first-line",
  "first-of-type",
  "focus",
  "focus-visible",
  "focus-within",
  "fullscreen",
  "has",
  "horizontal",
  "hover",
  "in-range",
  "indeterminate",
  "invalid",
  "is",
  "lang",
  "last-child",
  "last-of-type",
  "link",
  "marker",
  "modal",
  "not",
  "nth-child",
  "nth-last-child",
  "nth-last-of-type",
  "nth-of-type",
  "only-child",
  "only-of-type",
  "open",
  "optional",
  "out-of-range",
  "picker",
  "picker-icon",
  "placeholder",
  "placeholder-shown",
  "popover-open",
  "read-only",
  "read-write",
  "required",
  "root",
  "selection",
  "start",
  "target",
  "target-within",
  "user-invalid",
  "user-valid",
  "valid",
  "vertical",
  "visited",
  "where",
  "-moz-any-link",
  "-moz-color-swatch",
  "-moz-focus-inner",
  "-moz-focus-outer",
  "-moz-focusring",
  "-moz-list-bullet",
  "-moz-list-number",
  "-moz-meter-bar",
  "-moz-placeholder",
  "-moz-progress-bar",
  "-moz-range-progress",
  "-moz-range-thumb",
  "-moz-range-track",
  "-moz-selection",
  "-moz-ui-invalid",
  "-moz-ui-valid",
  "-ms-check",
  "-ms-clear",
  "-ms-expand",
  "-ms-input-placeholder",
  "-ms-reveal",
  "-ms-value",
  "-webkit-any-link",
  "-webkit-autofill",
  "-webkit-calendar-picker-indicator",
  "-webkit-caps-lock-indicator",
  "-webkit-clear-button",
  "-webkit-color-swatch",
  "-webkit-contacts-auto-fill-button",
  "-webkit-credentials-auto-fill-button",
  "-webkit-details-marker",
  "-webkit-inner-spin-button",
  "-webkit-input-placeholder",
  "-webkit-meter-bar",
  "-webkit-outer-spin-button",
  "-webkit-progress-bar",
  "-webkit-progress-inner-value",
  "-webkit-progress-value",
  "-webkit-resizer",
  "-webkit-scrollbar",
  "-webkit-scrollbar-button",
  "-webkit-scrollbar-corner",
  "-webkit-scrollbar-thumb",
  "-webkit-scrollbar-track",
  "-webkit-scrollbar-track-piece",
  "-webkit-search-cancel-button",
  "-webkit-search-decoration",
  "-webkit-search-results-button",
  "-webkit-slider-runnable-track",
  "-webkit-slider-thumb",
  "-webkit-strong-password-auto-fill-button",
  "-webkit-textfield-decoration-container",
]

let allowedFunctions = [
  "",
  "abs",
  "acos",
  "alpha",
  "anchor",
  "anchor-size",
  "asin",
  "atan",
  "atan2",
  "blur",
  "brightness",
  "calc",
  "calc-interpolate",
  "calc-mix",
  "calc-size",
  "circle",
  "clamp",
  "color",
  "color-interpolate",
  "color-layers",
  "color-mix",
  "conic-gradient",
  "contrast",
  "contrast-color",
  "cos",
  "counter",
  "counters",
  "cubic-bezier",
  "device-cmyk",
  "drop-shadow",
  "dynamic-range-limit-mix",
  "ellipse",
  "env",
  "exp",
  "fit-content",
  "freeform-gradient",
  "grayscale",
  "hdr-color",
  "hsl",
  "hsla",
  "hue-rotate",
  "hwb",
  "hypot",
  "ictcp",
  "inherit",
  "inset",
  "invert",
  "jzazbz",
  "jzczhz",
  "lab",
  "lch",
  "leader",
  "light-dark",
  "linear",
  "linear-gradient",
  "log",
  "matrix",
  "matrix3d",
  "max",
  "mesh-gradient",
  "min",
  "minmax",
  "mod",
  "oklab",
  "oklch",
  "opacity",
  "palette-mix",
  "path",
  "perspective",
  "polygon",
  "pow",
  "progress",
  "radial-gradient",
  "random",
  "random-item",
  "ray",
  "rect",
  "rem",
  "repeat",
  "repeating-conic-gradient",
  "repeating-linear-gradient",
  "repeating-radial-gradient",
  "rgb",
  "rgba",
  "rotate",
  "rotate3d",
  "rotatex",
  "rotatey",
  "rotatez",
  "round",
  "saturate",
  "scale",
  "scale3d",
  "scalex",
  "scaley",
  "scalez",
  "scroll",
  "sepia",
  "shape",
  "sibling-count",
  "sibling-index",
  "sign",
  "sin",
  "skew",
  "skewx",
  "skewy",
  "sqrt",
  "steps",
  "stripes",
  "superellipse",
  "symbols",
  "tan",
  "transform-interpolate",
  "transform-mix",
  "translate",
  "translate3d",
  "translatex",
  "translatey",
  "translatez",
  "var",
  "view",
  "xywh",
  "-moz-linear-gradient",
  "-moz-radial-gradient",
  "-moz-repeating-linear-gradient",
  "-moz-repeating-radial-gradient",
  "-o-linear-gradient",
  "-o-radial-gradient",
  "-o-repeating-linear-gradient",
  "-o-repeating-radial-gradient",
  "-webkit-linear-gradient",
  "-webkit-radial-gradient",
  "-webkit-repeating-linear-gradient",
  "-webkit-repeating-radial-gradient",
]

let selectorPattern = /^[.:][\w\u0080-\uFFFF\s.:,>+~*()#-]+$/
let incompleteSelectorPattern = /[>+~]\s*(?:[,>+~)]|$)|,\s*(?:[,)]|$)|[.#](?![\w\u0080-\uFFFF-])|\(\s*[,)]/
let afterPseudoNamePattern = /[^\w-][\s\S]*$/
let customPropertyPattern = /^--[a-zA-Z][\w-]*$/
let upperCasePattern = /[A-Z]/g
let leadingHyphenPattern = /^-(?!(?:webkit|moz|ms|o)-)/
let quotedOrEmbeddedImagePattern = /(^|[ \t\r\n\f,(])url\([ \t\r\n\f]*(?:"data:image\/[^"\\\r\n\f]*"|'data:image\/[^'\\\r\n\f]*'|data:image\/[^"'()\\\s]*)[ \t\r\n\f]*\)|"(?:[^"\\\r\n\f]|\\[^"'\\\r\n\f])*"|'(?:[^'\\\r\n\f]|\\[^"'\\\r\n\f])*'/gi
let quotePattern = /[\"']/
let beforeFunctionNamePattern = /^[\s\S]*[\s,()+*\/]/
let trailingSemicolonPattern = /[;\s]+$/
let unsafeUnquotedPattern = /[;@{}<>\\]|\/\*/
let fontFamilyPattern = /^[^\"\\{};<>\r\n\f]+$/
let unsafeFontUrlPattern = /[\"'\\(){}<>\s]/
let fontWeightPattern = /^[\w\s.]*$/

let hasBalancedBrackets = str => {
  let openBrackets = []
  let isNested =
    str
    ->String.split("")
    ->Array.every(char =>
      switch char {
      | "(" | "[" =>
        openBrackets->Array.push(char)
        true
      | ")" => openBrackets->Array.pop === Some("(")
      | "]" => openBrackets->Array.pop === Some("[")
      | _ => true
      }
    )
  isNested && openBrackets->Array.length === 0
}

let hasOnlyAllowedPseudos = selector =>
  selector
  ->String.split(":")
  ->Array.sliceToEnd(~start=1)
  ->Array.every(part => {
    let name = part->String.replaceRegExp(afterPseudoNamePattern, "")->String.toLowerCase
    part === "" || allowedPseudos->Array.includes(name)
  })

let hasOnlyAllowedFunctions = value => {
  let segments = value->String.split("(")
  segments
  ->Array.slice(~start=0, ~end=segments->Array.length - 1)
  ->Array.every(segment => {
    let name = segment->String.replaceRegExp(beforeFunctionNamePattern, "")->String.toLowerCase
    allowedFunctions->Array.includes(name)
  })
}

let isSafeSelector = selector =>
  selectorPattern->RegExp.test(selector) &&
  !(selector->String.endsWith(":")) &&
  !(incompleteSelectorPattern->RegExp.test(selector)) &&
  selector->hasBalancedBrackets &&
  selector->hasOnlyAllowedPseudos

let isSafeProperty = property => {
  let normalized = property->String.replaceRegExp(upperCasePattern, "-$&")->String.toLowerCase
  let name = property->String.includes("-")
    ? normalized
    : normalized->String.replaceRegExp(leadingHyphenPattern, "")
  customPropertyPattern->RegExp.test(property) ||
  name->StyleProperties.isAllowed ||
  property->String.toLowerCase->StyleProperties.isAllowed
}

let isSafeValue = value => {
  let unquoted = value->String.replaceRegExp(quotedOrEmbeddedImagePattern, "$1 ")
  !(unsafeUnquotedPattern->RegExp.test(unquoted)) &&
  !(quotePattern->RegExp.test(unquoted)) &&
  unquoted->hasBalancedBrackets &&
  unquoted->hasOnlyAllowedFunctions
}

let sanitizeValue = value => {
  let trimmed = value->String.replaceRegExp(trailingSemicolonPattern, "")
  trimmed->isSafeValue ? Some(trimmed) : None
}

type ignoredKind =
  | @as("variable") Variable
  | @as("declaration") Declaration
  | @as("selector") Selector
  | @as("font") Font

let maxIgnoredPerLog = 50
let maxIgnoredNameLength = 100

let reportedIgnored = Set.make()
let pendingIgnored: ref<array<(ignoredKind, string)>> = ref([])

let warnIgnored = (kind: ignoredKind, name) => {
  let kindName = (kind :> string)
  let id = `${kindName}:${name}`
  if !(reportedIgnored->Set.has(id)) {
    reportedIgnored->Set.add(id)
    Console.warn(`Ignored unsupported ${kindName} in SDK styles: '${name}'`)
    pendingIgnored.contents->Array.push((kind, name))
  }
}

let logIgnored = (~logger: HyperLoggerTypes.loggerMake) => {
  let pending = pendingIgnored.contents
  pendingIgnored := []
  if pending->Array.length > 0 {
    let logged = pending->Array.slice(~start=0, ~end=maxIgnoredPerLog)
    let groups = [Variable, Declaration, Selector, Font]->Array.filterMap(kind => {
      let names = logged->Array.filterMap(((itemKind, name)) =>
        itemKind === kind
          ? Some(
              name
              ->AppearanceLogger.removeQueryStrings
              ->AppearanceLogger.truncate(~maxLength=maxIgnoredNameLength)
              ->JSON.Encode.string,
            )
          : None
      )
      names->Array.length > 0 ? Some(`${(kind :> string)}s`, names->JSON.Encode.array) : None
    })
    let omittedCount = pending->Array.length - logged->Array.length
    let omitted = omittedCount > 0 ? [("omittedCount", omittedCount->JSON.Encode.int)] : []
    logger.setLogError(
      ~value=groups->Array.concat(omitted)->CommonUtils.getJsonStringFromArrayOfJson,
      ~eventName=APPEARANCE_STYLE_IGNORED,
      ~logType=WARNING,
      ~logCategory=USER_ERROR,
    )
  }
}

let isSelector = key => key->String.startsWith(":") || key->String.startsWith(".")

let sanitizeDeclarations = (declarations: Dict.t<JSON.t>, ~selector) =>
  declarations
  ->Dict.toArray
  ->Array.filterMap(((property, value)) =>
    switch value->JSON.Decode.string->Option.flatMap(sanitizeValue) {
    | Some(safeValue) if property->isSafeProperty =>
      Some((property, safeValue->JSON.Encode.string))
    | _ if value === JSON.Encode.null => Some((property, value))
    | _ =>
      warnIgnored(Declaration, `${selector} ${property}`)
      None
    }
  )
  ->Dict.fromArray

let sanitizeRules = (rules: JSON.t) =>
  rules
  ->JSON.Decode.object
  ->Option.getOr(Dict.make())
  ->Dict.toArray
  ->Array.filterMap(((selector, value)) =>
    switch value->JSON.Decode.object {
    | Some(declarations) if selector->isSelector && selector->isSafeSelector =>
      Some((selector, declarations->sanitizeDeclarations(~selector)->JSON.Encode.object))
    | _ if value === JSON.Encode.null => Some((selector, value))
    | _ =>
      warnIgnored(Selector, selector)
      None
    }
  )
  ->Dict.fromArray
  ->JSON.Encode.object

let sanitizeVariables = (variables: Dict.t<JSON.t>) =>
  variables
  ->Dict.toArray
  ->Array.filterMap(((key, value)) =>
    switch value->JSON.Decode.string {
    | None => Some((key, value))
    | Some(str) =>
      switch str->sanitizeValue {
      | Some(safeValue) => Some((key, safeValue->JSON.Encode.string))
      | None =>
        warnIgnored(Variable, key)
        None
      }
    }
  )
  ->Dict.fromArray

@new external makeUrlWithBase: (string, string) => URLModule.url = "URL"

let isAllowedFontUrl = (url, ~host, ~sdkUrl) =>
  try {
    let origin = makeUrlWithBase(url, sdkUrl).origin
    [`https://${host}`, `http://${host}`, makeUrlWithBase(sdkUrl, sdkUrl).origin]->Array.includes(
      origin,
    )
  } catch {
  | _ => false
  }

let sanitizeFont = (font: CardThemeType.fonts, ~sdkUrl): option<CardThemeType.fonts> => {
  let font = {...font, cssSrc: font.cssSrc->String.trim}
  let isAllowed = if font.cssSrc !== "" {
    font.cssSrc->isAllowedFontUrl(~host="fonts.googleapis.com", ~sdkUrl)
  } else {
    fontFamilyPattern->RegExp.test(font.family) &&
    font.src !== "" &&
    !(unsafeFontUrlPattern->RegExp.test(font.src)) &&
    font.src->isAllowedFontUrl(~host="fonts.gstatic.com", ~sdkUrl)
  }
  if isAllowed {
    Some({...font, weight: fontWeightPattern->RegExp.test(font.weight) ? font.weight : ""})
  } else {
    warnIgnored(Font, font.cssSrc !== "" ? font.cssSrc : font.family)
    None
  }
}
