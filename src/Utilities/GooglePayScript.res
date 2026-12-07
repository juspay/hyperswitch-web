let url = "https://pay.google.com/gp/p/js/pay.js"
let retryDelayMs = 500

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

let wait = ms => Promise.make((resolve, _) => setTimeout(resolve, ms)->ignore)

let loadOnce = () =>
  Promise.make((resolve, reject) => {
    // A tag that already loaded or failed never fires load again, so start over with a fresh one.
    Window.querySelector(`script[src="${url}"]`)->Nullable.toOption->Option.forEach(Window.remove)
    let script = Window.createElement("script")
    script->Window.elementSrc(url)
    script->Window.elementOnload(() =>
      if isReady() {
        resolve()
      } else {
        reject(Error.make("Google Pay script loaded without PaymentsClient")->Error.toException)
      }
    )
    script->Window.elementOnerror(reject)
    Window.body->Window.appendChild(script)
  })

let inFlight: ref<option<promise<unit>>> = ref(None)

// Resolves once google.payments.api.PaymentsClient can be constructed; shared by all callers.
let load = () =>
  if isReady() {
    Promise.resolve()
  } else {
    switch inFlight.contents {
    | Some(promise) => promise
    | None =>
      let promise =
        loadOnce()
        ->Promise.catch(_ => wait(retryDelayMs)->Promise.then(loadOnce))
        ->Promise.finally(() => inFlight := None)
      inFlight := Some(promise)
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
