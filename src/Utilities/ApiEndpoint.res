let switchToInteg = false
let isLocal = false
let sdkDomainUrl = `${GlobalVars.sdkUrl}${GlobalVars.repoPublicPath}`

let apiEndPoint: ref<option<string>> = ref(None)

let isValidEndPoint = endpoint =>
  endpoint === GlobalVars.backendEndPoint ||
  endpoint === GlobalVars.confirmEndPoint ||
  PaymentMessageSecurity.isSecureApiUrl(endpoint)

let setApiEndPoint = endpoint =>
  if isValidEndPoint(endpoint) {
    apiEndPoint := Some(endpoint)
  }

let getFullscreenIframeUrl = (~sdkDomain=sdkDomainUrl, ~fullscreenType) => {
  let fullscreenType = fullscreenType === "" ? "fullscreen" : fullscreenType
  let url = `${sdkDomain}/fullscreenIndex.html?fullscreenType=${fullscreenType}`
  switch apiEndPoint.contents {
  | Some(endpoint) if endpoint !== "" => `${url}&endpoint=${endpoint}`
  | _ => url
  }
}

let getApiEndPoint = (~publishableKey="", ~isConfirmCall=false) => {
  let testMode = publishableKey->String.startsWith("pk_snd_")
  switch apiEndPoint.contents {
  | Some(str) => str
  | None =>
    let backendEndPoint = isConfirmCall ? GlobalVars.confirmEndPoint : GlobalVars.backendEndPoint
    GlobalVars.isProd && testMode ? "https://beta.hyperswitch.io/api" : backendEndPoint
  }
}

let getValidEndPointOrDefault = (endpoint, ~publishableKey) =>
  isValidEndPoint(endpoint) ? endpoint : getApiEndPoint(~publishableKey)

let applyCustomBackendUrl = (customBackendUrl, ~logger: HyperLoggerTypes.loggerMake) => {
  if customBackendUrl === "" {
    ""
  } else if isValidEndPoint(customBackendUrl) {
    apiEndPoint := Some(customBackendUrl)
    customBackendUrl
  } else {
    apiEndPoint := None
    let message = "customBackendUrl must be an https URL without credentials. It is ignored and the default backend is used."
    Console.warn(message)
    logger.setLogError(~value=message, ~eventName=INVALID_FORMAT, ~logType=WARNING)
    ""
  }
}

// Canonical Hyperswitch-hosted backend by env, independent of any self-hosted
// ENV_BACKEND_URL. Mirrors the sdkUrl / backendEndPoint host family that the vault iframe
// is served from and calls (prod → checkout, sandbox / local → beta, integ → dev).
let hyperswitchVaultEndPoint = (~publishableKey="") => {
  let testMode = publishableKey->String.startsWith("pk_snd_")

  if GlobalVars.isProd && !testMode {
    "https://checkout.hyperswitch.io/api"
  } else if GlobalVars.isInteg {
    "https://dev.hyperswitch.io/api"
  } else {
    "https://beta.hyperswitch.io/api"
  }
}

// Endpoint for vault operations: card tokenisation inside the nested iframe and the
// payment-method-session update / confirm calls (e.g.
// `${endpoint}/v1/payment-method-sessions/{id}/update-saved-payment-method`). A PCI
// merchant keeps the build endpoint (which may be a self-hosted ENV_BACKEND_URL); a
// non-PCI merchant routes to Hyperswitch's hosted backend so raw card data never reaches
// a self-hosted backend.
let getVaultEndPoint = (~publishableKey="") =>
  GlobalVars.isPciCompliant || GlobalVars.isLocal
    ? getApiEndPoint(~publishableKey)
    : hyperswitchVaultEndPoint(~publishableKey)

// Hyperswitch-hosted SDK origin by env (mirrors webpack getSdkUrl: prod → checkout,
// sandbox / local → beta, integ → dev).
let hyperswitchVaultSdkUrl = if GlobalVars.isProd {
  "https://checkout.hyperswitch.io"
} else if GlobalVars.isSandbox {
  "https://beta.hyperswitch.io"
} else {
  "https://dev.hyperswitch.io"
}

// Origin the inner vault iframe is served from. PCI merchants serve it from the build's
// own sdkDomainUrl; non-PCI merchants serve it from Hyperswitch so the card-collection
// iframe never loads from a self-hosted origin. repoPublicPath is preserved so the
// versioned asset path matches the deployed SDK.
let vaultSdkDomainUrl =
  GlobalVars.isPciCompliant || GlobalVars.isLocal
    ? sdkDomainUrl
    : `${hyperswitchVaultSdkUrl}${GlobalVars.repoPublicPath}`

let addCustomPodHeader = (arr: array<(string, string)>, ~customPodUri=?) => {
  switch customPodUri {
  | Some("")
  | None => ()
  | Some(customPodVal) => arr->Array.push(("x-feature", customPodVal))
  }
  arr->Dict.fromArray
}
