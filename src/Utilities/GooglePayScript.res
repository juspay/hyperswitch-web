let url = "https://pay.google.com/gp/p/js/pay.js"
let retryDelayMs = 500

let isReady: unit => bool = %raw(`function () {
  var google = window.google;
  return !!(google && google.payments && google.payments.api &&
    typeof google.payments.api.PaymentsClient === "function");
}`)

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
