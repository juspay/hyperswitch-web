type wallet = ApplePay | GooglePay | SamsungPay

type googlePayments = {api: Nullable.t<unknown>}
type google = {payments: Nullable.t<googlePayments>}
@val @scope("window") external google: Nullable.t<google> = "google"
@val @scope("window") external samsungPay: Nullable.t<unknown> = "SamsungPay"
@send
external addScriptEventListener: (Dom.element, string, unit => unit) => unit = "addEventListener"

let loadTimeoutMs = 5000
let isPreloaded = ref(false)
let pendingLoads: Map.t<wallet, promise<unit>> = Map.make()

let getUrl = wallet =>
  switch wallet {
  | ApplePay => "https://applepay.cdn-apple.com/jsapi/v1/apple-pay-sdk.js"
  | GooglePay => "https://pay.google.com/gp/p/js/pay.js"
  | SamsungPay => "https://img.mpay.samsung.com/gsmpi/sdk/samsungpay_web_sdk.js"
  }

let findScript = wallet =>
  Window.querySelector(`script[src="${wallet->getUrl}"]`)->Nullable.toOption

let appendScript = (wallet, ~logger: HyperLoggerTypes.loggerMake) =>
  if wallet->findScript->Option.isNone {
    let script = Window.createElement("script")
    script->Window.elementSrc(wallet->getUrl)
    switch wallet {
    | ApplePay =>
      script->Window.elementOnerror(err => {
        Console.error2("ERROR DURING LOADING APPLE PAY", err)
      })
    | GooglePay =>
      script->Window.elementOnerror(_ => {
        logger.setLogError(
          ~value="ERROR DURING LOADING GOOGLE PAY SCRIPT",
          ~eventName=GOOGLE_PAY_SCRIPT,
          // ~internalMetadata=err->formatException->JSON.stringify,
          ~paymentMethod="GOOGLE_PAY",
        )
      })
      logger.setLogInfo(~value="GooglePay Script Loaded", ~eventName=GOOGLE_PAY_SCRIPT)
    | SamsungPay =>
      script->Window.elementOnerror(_ => {
        logger.setLogError(
          ~value="ERROR DURING LOADING SAMSUNG PAY SCRIPT",
          ~eventName=SAMSUNG_PAY_SCRIPT,
          // ~internalMetadata=err->formatException->JSON.stringify,
          ~paymentMethod="SAMSUNG_PAY",
        )
      })
      script->Window.elementOnload(_ =>
        logger.setLogInfo(~value="SamsungPay Script Loaded", ~eventName=SAMSUNG_PAY_SCRIPT)
      )
    }
    Window.body->Window.appendChild(script)
  }

let preload = (~logger) => {
  isPreloaded := true
  [ApplePay, GooglePay, SamsungPay]->Array.forEach(wallet => wallet->appendScript(~logger))
}

let isAvailable = wallet =>
  isPreloaded.contents ||
  switch wallet {
  | ApplePay => ApplePayTypes.sessionForApplePay->Nullable.toOption->Option.isSome
  | GooglePay =>
    google
    ->Nullable.toOption
    ->Option.flatMap(google => google.payments->Nullable.toOption)
    ->Option.flatMap(payments => payments.api->Nullable.toOption)
    ->Option.isSome
  | SamsungPay => samsungPay->Nullable.toOption->Option.isSome
  }

let loadOnce = (wallet, ~logger: HyperLoggerTypes.loggerMake) =>
  switch pendingLoads->Map.get(wallet) {
  | Some(pendingLoad) => pendingLoad
  | None =>
    let pendingLoad = Promise.make((resolve, _) => {
      wallet->appendScript(~logger)
      let timeoutId = setTimeout(() => {
        let (eventName: HyperLoggerTypes.eventName, paymentMethod) = switch wallet {
        | ApplePay => (APPLE_PAY_FLOW, "APPLE_PAY")
        | GooglePay => (GOOGLE_PAY_SCRIPT, "GOOGLE_PAY")
        | SamsungPay => (SAMSUNG_PAY_SCRIPT, "SAMSUNG_PAY")
        }
        logger.setLogError(~value="WALLET SCRIPT LOAD TIMED OUT", ~eventName, ~paymentMethod)
        resolve()
      }, loadTimeoutMs)
      let onSettled = () => {
        clearTimeout(timeoutId)
        resolve()
      }
      wallet
      ->findScript
      ->Option.forEach(script => {
        script->addScriptEventListener("load", onSettled)
        script->addScriptEventListener("error", onSettled)
      })
    })
    pendingLoads->Map.set(wallet, pendingLoad)
    pendingLoad
  }

// Also runs the callback when the script fails, so callers report the wallet as unavailable.
let whenReady = (wallet, ~logger, callback) =>
  if wallet->isAvailable {
    callback()
  } else {
    wallet
    ->loadOnce(~logger)
    ->Promise.thenResolve(callback)
    ->Promise.catch(_ => Promise.resolve())
    ->ignore
  }
