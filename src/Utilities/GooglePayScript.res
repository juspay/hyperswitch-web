let url = "https://pay.google.com/gp/p/js/pay.js"
let retryDelayMs = 500
let timeoutMs = 8000

type api = {@as("PaymentsClient") paymentsClient: Nullable.t<unknown>}
type payments = {api: Nullable.t<api>}
type google = {payments: Nullable.t<payments>}
@val @scope("window") external google: Nullable.t<google> = "google"

let isReady = () =>
  google
  ->Nullable.toOption
  ->Option.flatMap(google => google.payments->Nullable.toOption)
  ->Option.flatMap(payments => payments.api->Nullable.toOption)
  ->Option.flatMap(api => api.paymentsClient->Nullable.toOption)
  ->Option.isSome

let withTimeout = promise =>
  Promise.race([
    promise,
    Utils.delay(timeoutMs)->Promise.then(_ =>
      Promise.reject(Error.make("Google Pay script loading timed out")->Error.toException)
    ),
  ])

let loadOnce = (~isRetry) =>
  Promise.make((resolve, reject) => {
    let existing = Window.querySelector(`script[src="${url}"]`)->Nullable.toOption
    let hasFailed = script =>
      script->Window.getAttribute("data-status")->Nullable.toOption == Some("error")
    // Reuse a tag that may still be loading, such as the merchant's own; replace it only after a failure.
    let script = switch existing {
    | Some(script) if !isRetry && !hasFailed(script) => script
    | _ =>
      existing->Option.forEach(Window.remove)
      let script = Window.createElement("script")
      script->Window.elementSrc(url)
      script
    }
    script->Window.addElementEventListener(
      "load",
      _ =>
        if isReady() {
          script->Window.setAttribute("data-status", "ready")
          resolve()
        } else {
          script->Window.setAttribute("data-status", "error")
          reject(Error.make("Google Pay script loaded without PaymentsClient")->Error.toException)
        },
      {once: true},
    )
    script->Window.addElementEventListener(
      "error",
      _ => {
        script->Window.setAttribute("data-status", "error")
        reject(Error.make("Google Pay script failed to load")->Error.toException)
      },
      {once: true},
    )
    if script->Window.Element.isConnected->not {
      Window.body->Window.appendChild(script)
    }
  })

// A failed load is kept, so later callers do not request pay.js again.
let loadPromise: ref<option<promise<unit>>> = ref(None)

// Resolves once google.payments.api.PaymentsClient can be constructed; shared by all callers.
let load = () =>
  if isReady() {
    Promise.resolve()
  } else {
    switch loadPromise.contents {
    | Some(promise) => promise
    | None =>
      let promise =
        loadOnce(~isRetry=false)
        ->Promise.catch(_ => Utils.delay(retryDelayMs)->Promise.then(_ => loadOnce(~isRetry=true)))
        ->withTimeout
      loadPromise := Some(promise)
      promise
    }
  }

type status = Loading | Ready | Failed

let useStatus = () => {
  let (status, setStatus) = React.useState(_ => isReady() ? Ready : Loading)

  React.useEffect0(() => {
    load()
    ->Promise.thenResolve(() => setStatus(_ => Ready))
    ->Promise.catch(_ => {
      setStatus(_ => Failed)
      Promise.resolve()
    })
    ->ignore
    None
  })

  status
}
