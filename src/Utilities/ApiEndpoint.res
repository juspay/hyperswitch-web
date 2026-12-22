let switchToInteg = false
let isLocal = false
let sdkDomainUrl = `${GlobalVars.sdkUrl}${GlobalVars.repoPublicPath}`

let apiEndPoint: ref<option<string>> = ref(None)

let loopbackHosts = ["localhost", "127.0.0.1", "[::1]"]

let isAllowedAbsoluteApiUrl = url =>
  PaymentMessageSecurity.httpUrl(url)->Option.mapOr(false, parsed =>
    parsed.protocol === "https:" ||
      (!GlobalVars.isProd && loopbackHosts->Array.includes(parsed.hostname))
  )

let isRelativeSameSiteEndpoint = endpoint => {
  let origin = Window.Location.origin
  try {
    PaymentMessageSecurity.parseUrl(`${endpoint}/payments`, ~base=origin).origin === origin
  } catch {
  | _ => false
  }
}

let isValidEndPoint = endpoint =>
  endpoint !== "" && (isAllowedAbsoluteApiUrl(endpoint) || isRelativeSameSiteEndpoint(endpoint))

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

let applyCustomBackendUrl = (customBackendUrl, ~logger: HyperLoggerTypes.loggerMake) =>
  if customBackendUrl !== "" {
    if isValidEndPoint(customBackendUrl) {
      setApiEndPoint(customBackendUrl)
    } else {
      let message = "customBackendUrl must be a full https URL without a username or password, such as https://api.example.com."
      ErrorUtils.manageErrorWarning(INVALID_FORMAT, ~dynamicStr=message, ~logger)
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
