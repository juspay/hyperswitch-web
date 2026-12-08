let defaultMaxRetries = 3
let defaultInitialDelay = 500
let backoffFactor = 2

let isChunkLoadError = error => JsExn.name(error) === Some("ChunkLoadError")

let isTimeout = error => JsExn.message(error)->Option.getOr("")->String.includes("(timeout: ")

let shouldRetry = (error, ~retriesLeft) =>
  retriesLeft > 0 && isChunkLoadError(error) && !isTimeout(error)

let wait = ms => Promise.make((resolve, _) => setTimeout(() => resolve(), ms)->ignore)

let rec importWithRetry = (load, ~retriesLeft, ~delay) =>
  load()->Promise.catch(exn =>
    switch exn->JsExn.fromException {
    | Some(error) if shouldRetry(error, ~retriesLeft) =>
      wait(delay)->Promise.then(() =>
        importWithRetry(load, ~retriesLeft=retriesLeft - 1, ~delay=delay * backoffFactor)
      )
    | Some(error) => JsExn.throw(error)
    | None => throw(exn)
    }
  )

let lazyWithRetry = (load, ~maxRetries=defaultMaxRetries, ~initialDelay=defaultInitialDelay) =>
  React.lazy_(() => importWithRetry(load, ~retriesLeft=maxRetries, ~delay=initialDelay))
