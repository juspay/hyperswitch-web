open HyperLoggerTypes
open LoggerUtils

let logFileToObj = logFile => {
  [
    ("timestamp", logFile.timestamp->JSON.Encode.string),
    (
      "log_type",
      switch logFile.logType {
      | DEBUG => "DEBUG"
      | INFO => "INFO"
      | ERROR => "ERROR"
      | WARNING => "WARNING"
      | SILENT => "SILENT"
      }->JSON.Encode.string,
    ),
    ("component", "WEB"->JSON.Encode.string),
    (
      "category",
      switch logFile.category {
      | API => "API"
      | USER_ERROR => "USER_ERROR"
      | USER_EVENT => "USER_EVENT"
      | MERCHANT_EVENT => "MERCHANT_EVENT"
      }->JSON.Encode.string,
    ),
    ("source", logFile.source->convertToScreamingSnakeCase->JSON.Encode.string),
    ("version", logFile.version->JSON.Encode.string),
    ("value", logFile.value->JSON.Encode.string),
    // ("internal_metadata", logFile.internalMetadata->JSON.Encode.string),
    ("session_id", logFile.sessionId->JSON.Encode.string),
    ("merchant_id", logFile.merchantId->JSON.Encode.string),
    ("payment_id", logFile.paymentId->JSON.Encode.string),
    ("app_id", logFile.appId->JSON.Encode.string),
    ("platform", logFile.platform->convertToScreamingSnakeCase->JSON.Encode.string),
    ("user_agent", logFile.userAgent->JSON.Encode.string),
    ("event_name", logFile.eventName->eventNameToStrMapper->JSON.Encode.string),
    ("browser_name", logFile.browserName->convertToScreamingSnakeCase->JSON.Encode.string),
    ("browser_version", logFile.browserVersion->JSON.Encode.string),
    ("latency", logFile.latency->JSON.Encode.string),
    ("first_event", logFile.firstEvent->Utils.getStringFromBool->JSON.Encode.string),
    ("payment_method", logFile.paymentMethod->convertToScreamingSnakeCase->JSON.Encode.string),
  ]
  ->Dict.fromArray
  ->JSON.Encode.object
}

let getRefFromOption = val => {
  let innerValue = val->Option.getOr("")
  ref(innerValue)
}
let getSourceString = source => {
  switch source {
  | Loader => "hyper_loader"
  | Elements(paymentMode) => {
      let formattedPaymentMode =
        paymentMode
        ->CardThemeType.getPaymentModeToStrMapper
        ->toSnakeCaseWithSeparator("_")
      "hyper" ++ formattedPaymentMode
    }
  | Headless => "headless"
  }
}

let isPaymentStarted = ref(Window.Location.href->String.includes("/fullscreenIndex.html"))

let make = (
  ~sessionId=?,
  ~source: source,
  ~clientSecret=?,
  ~merchantId=?,
  ~metadata=?,
  ~sdkAuthorization=?,
) => {
  let loggingLevel = switch GlobalVars.loggingLevelStr {
  | "DEBUG" => DEBUG
  | "INFO" => INFO
  | "WARNING" => WARNING
  | "ERROR" => ERROR
  | "SILENT"
  | _ =>
    SILENT
  }
  let mainLogFile: array<logFile> = []
  let sessionId = getRefFromOption(sessionId)
  let setSessionId = value => {
    sessionId := value
  }
  let sourceString = source->getSourceString

  let events = ref(Dict.make())
  let eventsCounter = ref(Dict.make())

  let timeOut = ref(None)

  let merchantId = getRefFromOption(merchantId)
  let setMerchantId = value => {
    merchantId := value
  }

  let metadata = ref(metadata->Option.getOr(JSON.Encode.null))

  let setMetadata = value => {
    metadata := value
  }

  let calculateAndUpdateCounterHook = eventName => {
    let updatedCounter = switch eventsCounter.contents->Dict.get(eventName) {
    | Some(num) => num + 1
    | None => 1
    }
    eventsCounter.contents->Dict.set(eventName, updatedCounter)
    updatedCounter
  }

  let startsPayment = eventName =>
    switch eventName {
    | PAYMENT_CONFIRM_TRIGGERED
    | CONFIRM_CALL_INIT
    | RETRIEVE_CALL_INIT
    | PAYMENT_METHOD_SESSION_TOKENIZE_INIT
    | PAYMENT_METHOD_SESSION_CONFIRM_CALL_INIT
    | PAYMENT_METHOD_SESSION_UPDATE_CALL_INIT => true
    | PAYMENT_DATA_FILLED => source == Loader
    | _ => false
    }

  let conditionalLogPush = (log: logFile) => {
    if log.eventName->startsPayment {
      isPaymentStarted := true
    }
    let maxLogsPushedPerEventName = GlobalVars.maxLogsPushedPerEventName
    let conditionalEventName = switch log.eventName {
    | INPUT_FIELD_CHANGED => log.value // to enforce rate limiting for each input field independently
    | _ => ""
    }
    let eventName = log.eventName->eventNameToStrMapper ++ conditionalEventName

    let counter = eventName->calculateAndUpdateCounterHook
    if GlobalVars.enableLogging && counter <= maxLogsPushedPerEventName {
      switch loggingLevel {
      | DEBUG => log->Array.push(mainLogFile, _)->ignore
      | INFO =>
        [INFO, WARNING, ERROR]->Array.includes(log.logType)
          ? log->Array.push(mainLogFile, _)->ignore
          : ()
      | WARNING =>
        [WARNING, ERROR]->Array.includes(log.logType) ? log->Array.push(mainLogFile, _)->ignore : ()
      | ERROR => [ERROR]->Array.includes(log.logType) ? log->Array.push(mainLogFile, _)->ignore : ()
      | SILENT => ()
      }
    }
  }

  let beaconApiCall = data => {
    if data->Array.length > 0 {
      let logData = data->Array.map(logFileToObj)->JSON.Encode.array->JSON.stringify
      Window.Navigator.sendBeacon(GlobalVars.logEndpoint, logData)
    }
  }
  let sendCachedLogsFromIDB = async () => {
    try {
      let logs = await takeLogsFromIndexedDB()
      beaconApiCall(logs)
    } catch {
    | _ => ()
    }
  }

  let clientSecret = getRefFromOption(clientSecret)

  let setClientSecret = value => {
    clientSecret := value
  }

  let sdkAuthorization = ref(sdkAuthorization->Utils.getNonEmptyOption)

  let setSdkAuthorization = value => {
    sdkAuthorization := if value === "" {
        None
      } else {
        Some(value)
      }
  }

  // Flows without a payment (e.g. payment method session) report their own id as payment_id.
  let paymentIdOverride = ref(None)

  let setPaymentId = value => {
    paymentIdOverride := Some(value)->Utils.getNonEmptyOption
  }

  let getPaymentId = () =>
    switch paymentIdOverride.contents {
    | Some(paymentId) => paymentId
    | None =>
      Utils.getPaymentIdOrExtractFromSdkAuth(
        ~clientSecret=clientSecret.contents,
        ~sdkAuthorization=sdkAuthorization.contents,
      )
    }

  let getMerchantId = () =>
    Utils.getMerchantIdOrExtractFromSdkAuth(
      ~merchantId=merchantId.contents,
      ~sdkAuthorization=sdkAuthorization.contents,
    )

  let sourceRef = ref(source->getSourceString)

  let setSource = value => {
    sourceRef := value
  }

  let clearLogFile = mainLogFile => {
    let len = mainLogFile->Array.length
    for _ in 0 to len - 1 {
      mainLogFile->Array.pop->ignore
    }
  }

  let sendLogsToIndexedDB = async () => {
    let logs = mainLogFile->Array.copy
    clearLogFile(mainLogFile)
    try {
      await saveLogsToIndexedDB(logs)
    } catch {
    | _ => mainLogFile->Array.unshiftMany(logs)
    }
  }

  let sendLogsOverNetwork = async () => {
    try {
      sendCachedLogsFromIDB()->ignore
      beaconApiCall(mainLogFile)
      clearLogFile(mainLogFile)
    } catch {
    | _ => ()
    }
  }
  let sendLogs = () => {
    timeOut.contents->Option.forEach(clearTimeout)
    timeOut := None

    if NetworkInformation.navigatorOnLine {
      sendLogsOverNetwork()->ignore
    } else {
      sendLogsToIndexedDB()->ignore
    }
  }

  let checkLogSizeAndSendData = () => {
    let sendNow =
      mainLogFile->Array.length > 8 ||
        mainLogFile->Array.some(log => [ERROR, DEBUG]->Array.includes(log.logType))
    let hasOnlyTyping = mainLogFile->Array.every(log => log.eventName === INPUT_FIELD_CHANGED)
    if sendNow {
      sendLogs()
    } else if (
      (isPaymentStarted.contents && !hasOnlyTyping) ||
        Window.window->Window.document->Window.readyState !== "complete"
    ) {
      Promise.resolve()
      ->Promise.thenResolve(_ =>
        if mainLogFile->Array.length > 0 {
          sendLogs()
        }
      )
      ->Promise.catch(_ => Promise.resolve())
      ->ignore
    } else if mainLogFile->Array.length > 0 && timeOut.contents->Option.isNone {
      timeOut := Some(setTimeout(sendLogs, 2000))
    }
  }

  let calculateLatencyHook = (~eventName, ~apiLogType=Method) => {
    let currentTimestamp = Date.now()
    let latency = switch eventName {
    | PAYMENT_ATTEMPT => {
        let appRenderedTimestamp = events.contents->Dict.get(APP_RENDERED->eventNameToStrMapper)
        switch appRenderedTimestamp {
        | Some(float) => currentTimestamp -. float
        | _ => 0.
        }
      }
    | _ => {
        let logRequestTimestamp =
          events.contents->Dict.get(eventName->eventNameToStrMapper ++ "_INIT")
        switch (logRequestTimestamp, apiLogType) {
        | (Some(_), Request) => 0.
        | (Some(float), _) => currentTimestamp -. float
        | _ => 0.
        }
      }
    }
    latency > 0. ? latency->Float.toString : ""
  }

  let checkAndPushMissedEvents = (eventName, paymentMethod) => {
    switch eventName {
    | PAYMENT_ATTEMPT => {
        let paymentMethodChangedEventStr = PAYMENT_METHOD_CHANGED->eventNameToStrMapper
        let paymentDataFilledEventStr = PAYMENT_DATA_FILLED->eventNameToStrMapper
        let localTimestamp = Date.now()->Float.toString
        let localTimestampFloat = localTimestamp->Float.fromString->Option.getOr(Date.now())
        let paymentMethodChangedEvent =
          events.contents->Dict.get(paymentMethodChangedEventStr)->Option.isNone
        let paymentDataFilledEvent =
          events.contents->Dict.get(paymentDataFilledEventStr)->Option.isNone
        if paymentMethodChangedEvent {
          {
            logType: INFO,
            timestamp: localTimestamp,
            sessionId: sessionId.contents,
            source: sourceString,
            version: GlobalVars.repoVersion,
            value: "",
            // internalMetadata: "",
            category: USER_EVENT,
            paymentId: getPaymentId(),
            merchantId: getMerchantId(),
            browserName: Utils.arrayOfNameAndVersion->Array.get(0)->Option.getOr("Others"),
            browserVersion: Utils.arrayOfNameAndVersion->Array.get(1)->Option.getOr("0"),
            platform: Window.Navigator.platform,
            userAgent: Window.Navigator.userAgent,
            appId: "",
            eventName: PAYMENT_METHOD_CHANGED,
            latency: "",
            paymentMethod,
            firstEvent: true,
            metadata: metadata.contents,
          }
          ->conditionalLogPush
          ->ignore
          events.contents->Dict.set(paymentMethodChangedEventStr, localTimestampFloat)
        }
        if paymentDataFilledEvent {
          {
            logType: INFO,
            timestamp: localTimestamp,
            sessionId: sessionId.contents,
            source: sourceString,
            version: GlobalVars.repoVersion,
            value: "",
            // internalMetadata: "",
            category: USER_EVENT,
            paymentId: getPaymentId(),
            merchantId: getMerchantId(),
            browserName: Utils.arrayOfNameAndVersion->Array.get(0)->Option.getOr("Others"),
            browserVersion: Utils.arrayOfNameAndVersion->Array.get(1)->Option.getOr("0"),
            platform: Window.Navigator.platform,
            userAgent: Window.Navigator.userAgent,
            appId: "",
            eventName: PAYMENT_DATA_FILLED,
            latency: "",
            paymentMethod,
            firstEvent: true,
            metadata: metadata.contents,
          }
          ->conditionalLogPush
          ->ignore
          events.contents->Dict.set(paymentDataFilledEventStr, localTimestampFloat)
        }
      }
    | _ => ()
    }
  }

  let setLogInfo = (
    ~value,
    // ~internalMetadata="",
    ~eventName,
    ~timestamp=?,
    ~latency=?,
    ~logType=INFO,
    ~logCategory=USER_EVENT,
    ~paymentMethod="",
  ) => {
    checkAndPushMissedEvents(eventName, paymentMethod)
    let eventNameStr = eventName->eventNameToStrMapper
    let firstEvent = events.contents->Dict.get(eventNameStr)->Option.isNone
    let latency = switch latency {
    | Some(lat) => lat->Float.toString
    | None => calculateLatencyHook(~eventName)
    }
    let localTimestamp = timestamp->Option.getOr(Date.now()->Float.toString)
    let localTimestampFloat = localTimestamp->Float.fromString->Option.getOr(Date.now())
    {
      logType,
      timestamp: localTimestamp,
      sessionId: sessionId.contents,
      source: sourceString,
      version: GlobalVars.repoVersion,
      value,
      // internalMetadata,
      category: logCategory,
      paymentId: getPaymentId(),
      merchantId: getMerchantId(),
      browserName: Utils.arrayOfNameAndVersion->Array.get(0)->Option.getOr("Others"),
      browserVersion: Utils.arrayOfNameAndVersion->Array.get(1)->Option.getOr("0"),
      platform: Window.Navigator.platform,
      userAgent: Window.Navigator.userAgent,
      appId: "",
      eventName,
      latency,
      paymentMethod,
      firstEvent,
      metadata: metadata.contents,
    }
    ->conditionalLogPush
    ->ignore
    checkLogSizeAndSendData()
    events.contents->Dict.set(eventNameStr, localTimestampFloat)
  }

  let setConfirmPaymentValue = (~paymentType) => {
    [("method", "confirmPayment"->JSON.Encode.string), ("type", paymentType->JSON.Encode.string)]
    ->Dict.fromArray
    ->JSON.Encode.object
  }

  let setLogApi = (
    ~value: setlogApiValueType,
    // ~internalMetadata: setlogApiValueType,
    ~eventName,
    ~timestamp=?,
    ~logType=INFO,
    ~logCategory=API,
    ~paymentMethod="",
    ~apiLogType=Request,
    ~isPaymentSession=false,
  ) => {
    let eventNameStr = eventName->eventNameToStrMapper
    let firstEvent = events.contents->Dict.get(eventNameStr)->Option.isNone
    let latency = calculateLatencyHook(~eventName, ~apiLogType)
    let localTimestamp = timestamp->Option.getOr(Date.now()->Float.toString)
    let localTimestampFloat = localTimestamp->Float.fromString->Option.getOr(Date.now())
    {
      logType,
      timestamp: localTimestamp,
      sessionId: sessionId.contents,
      source: isPaymentSession ? getSourceString(Headless) : sourceString,
      version: GlobalVars.repoVersion,
      value: switch value {
      | ArrayType(a) => a->Dict.fromArray->JSON.Encode.object->JSON.stringify
      | StringValue(a) => a
      },
      // internalMetadata: switch internalMetadata {
      // | ArrayType(a) => a->Dict.fromArray->JSON.Encode.object->JSON.stringify
      // | StringValue(a) => a
      // },
      category: logCategory,
      paymentId: getPaymentId(),
      merchantId: getMerchantId(),
      browserName: Utils.arrayOfNameAndVersion->Array.get(0)->Option.getOr("Others"),
      browserVersion: Utils.arrayOfNameAndVersion->Array.get(1)->Option.getOr("0"),
      platform: Window.Navigator.platform,
      userAgent: Window.Navigator.userAgent,
      appId: "",
      eventName,
      latency,
      paymentMethod,
      firstEvent,
      metadata: metadata.contents,
    }
    ->conditionalLogPush
    ->ignore
    checkLogSizeAndSendData()
    events.contents->Dict.set(eventNameStr, localTimestampFloat)
  }

  let setLogError = (
    ~value,
    // ~internalMetadata="",
    ~eventName,
    ~timestamp=?,
    ~latency=?,
    ~logType=ERROR,
    ~logCategory=USER_ERROR,
    ~paymentMethod="",
  ) => {
    let eventNameStr = eventName->eventNameToStrMapper
    let firstEvent = events.contents->Dict.get(eventNameStr)->Option.isNone
    let latency = switch latency {
    | Some(lat) => lat->Float.toString
    | None => calculateLatencyHook(~eventName)
    }
    let localTimestamp = timestamp->Option.getOr(Date.now()->Float.toString)
    let localTimestampFloat = localTimestamp->Float.fromString->Option.getOr(Date.now())
    {
      logType,
      timestamp: localTimestamp,
      sessionId: sessionId.contents,
      source: sourceString,
      version: GlobalVars.repoVersion,
      value,
      // internalMetadata,
      category: logCategory,
      paymentId: getPaymentId(),
      merchantId: getMerchantId(),
      browserName: Utils.arrayOfNameAndVersion->Array.get(0)->Option.getOr("Others"),
      browserVersion: Utils.arrayOfNameAndVersion->Array.get(1)->Option.getOr("0"),
      platform: Window.Navigator.platform,
      userAgent: Window.Navigator.userAgent,
      appId: "",
      eventName,
      latency,
      paymentMethod,
      firstEvent,
      metadata: metadata.contents,
    }
    ->conditionalLogPush
    ->ignore
    checkLogSizeAndSendData()
    events.contents->Dict.set(eventNameStr, localTimestampFloat)
  }

  let setLogInitiated = () => {
    let eventName: eventName = LOG_INITIATED
    let eventNameStr = eventName->eventNameToStrMapper
    let firstEvent = events.contents->Dict.get(eventNameStr)->Option.isNone
    let latency = calculateLatencyHook(~eventName)
    {
      logType: INFO,
      eventName,
      timestamp: Date.now()->Float.toString,
      sessionId: sessionId.contents,
      source: sourceString,
      version: GlobalVars.repoVersion,
      category: USER_EVENT,
      value: "log initiated",
      // internalMetadata: "",
      paymentId: getPaymentId(),
      merchantId: getMerchantId(),
      browserName: Utils.arrayOfNameAndVersion->Array.get(0)->Option.getOr("Others"),
      browserVersion: Utils.arrayOfNameAndVersion->Array.get(1)->Option.getOr("0"),
      platform: Window.Navigator.platform,
      userAgent: Window.Navigator.userAgent,
      appId: "",
      latency,
      paymentMethod: "",
      firstEvent,
      metadata: metadata.contents,
    }
    ->conditionalLogPush
    ->ignore
    checkLogSizeAndSendData()
    events.contents->Dict.set(eventNameStr, Date.now())
  }

  let flushOnExit = _event =>
    if mainLogFile->Array.length > 0 {
      sendLogs()
    }
  Window.addEventListener("pagehide", flushOnExit)
  Window.addEventListener("visibilitychange", event =>
    if Window.visibilityState === "hidden" {
      flushOnExit(event)
    }
  )

  {
    setLogInfo,
    setLogInitiated,
    setConfirmPaymentValue,
    sendLogs,
    setSessionId,
    setClientSecret,
    setSdkAuthorization,
    setPaymentId,
    setMerchantId,
    setMetadata,
    setLogApi,
    setLogError,
    setSource,
  }
}
