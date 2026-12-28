type integration
type scope
type instrumentation
type transport
type stackParser
type client

type tag = {mutable tag: string}
type hint = {originalException: tag}
external toJson: Exn.t => tag = "%identity"
external toExn: tag => Exn.t = "%identity"
type event
type sentryInitArg = {
  dsn: string,
  integrations: array<integration>,
  tracesSampleRate: float,
  tracePropagationTargets: array<string>,
  replaysSessionSampleRate: float,
  replaysOnErrorSampleRate: float,
}

external exnToJsExn: exn => option<Exn.t> = "%identity"

@module("@sentry/react")
external initSentry: sentryInitArg => unit = "init"

@module("@sentry/react")
external newBrowserTracing: unit => integration = "browserTracingIntegration"

type reactRouterV6BrowserTracingIntegrationArg = {useEffect: (unit => option<unit => unit>) => unit}

@module("@sentry/react")
external reactRouterV6BrowserTracingIntegration: reactRouterV6BrowserTracingIntegrationArg => integration =
  "reactRouterV6BrowserTracingIntegration"

@module("@sentry/react")
external newSentryReplay: unit => integration = "replayIntegration"

@module("@sentry/react")
external capture: Exn.t => unit = "captureException"

@module("@sentry/browser")
external makeFetchTransport: transport = "makeFetchTransport"

@module("@sentry/browser")
external defaultStackParser: stackParser = "defaultStackParser"

@module("@sentry/browser")
external getCurrentScope: unit => scope = "getCurrentScope"

type browserClientArg = {
  dsn: string,
  environment: string,
  transport: transport,
  stackParser: stackParser,
  integrations: array<integration>,
  tracesSampleRate: float,
  tracePropagationTargets: array<string>,
  replaysSessionSampleRate: float,
  replaysOnErrorSampleRate: float,
}

// External for BrowserClient class
@module("@sentry/browser") @new
external createBrowserClient: browserClientArg => client = "BrowserClient"

@module("@sentry/browser")
external getClient: unit => option<client> = "getClient"

@send external init: (client, unit) => unit = "init"
@send external setClient: (scope, client) => unit = "setClient"

module ErrorBoundary = {
  type fallbackArg = {
    error: Exn.t,
    componentStack: array<string>,
    resetError: unit => unit,
  }

  @module("@sentry/react") @react.component
  external make: (
    ~fallback: fallbackArg => React.element,
    ~children: React.element,
  ) => React.element = "ErrorBoundary"
}

let ownClient = ref(None)

let initiateSentry = (~dsn) => {
  try {
    let browserClient = createBrowserClient({
      dsn,
      environment: GlobalVars.isProd ? "production" : "development",
      transport: makeFetchTransport,
      stackParser: defaultStackParser,
      integrations: [
        newBrowserTracing(),
        reactRouterV6BrowserTracingIntegration({useEffect: React.useEffect0}),
        newSentryReplay(),
      ],
      tracesSampleRate: 0.1,
      tracePropagationTargets: [
        "localhost",
        "https://dev.hyperswitch.io",
        "https://beta.hyperswitch.io",
        "https://checkout.hyperswitch.io",
      ],
      replaysSessionSampleRate: 0.1,
      replaysOnErrorSampleRate: 1.0,
    })
    getCurrentScope()->setClient(browserClient)
    browserClient->init()
    ownClient := Some(browserClient)
  } catch {
  | err => Console.error(err)
  }
}

let initiateSentryJs = (~dsn) => {
  try {
    // A merchant on the same Sentry version shares this global client, so never replace theirs.
    if getClient()->Option.isNone {
      let browserClient = createBrowserClient({
        dsn,
        environment: GlobalVars.isProd ? "production" : "development",
        transport: makeFetchTransport,
        stackParser: defaultStackParser,
        integrations: [newBrowserTracing(), newSentryReplay()],
        tracesSampleRate: 1.0,
        tracePropagationTargets: ["localhost"],
        replaysSessionSampleRate: 0.1,
        replaysOnErrorSampleRate: 1.0,
      })
      getCurrentScope()->setClient(browserClient)
      browserClient->init()
      ownClient := Some(browserClient)
    }
  } catch {
  | err => Console.error(err)
  }
}

let captureException = (err: exn) => {
  let error = err->exnToJsExn
  switch error {
  | Some(e) if getClient() === ownClient.contents =>
    let z = e->toJson
    z.tag = "HyperTag"
    capture(toExn(z))
  | _ => ()
  }
}

let sentryLogger = callback => {
  try {
    callback()
  } catch {
  | err => captureException(err)
  }
}
