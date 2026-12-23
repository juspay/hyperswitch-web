import type { BrowserContext, Page } from "@playwright/test";
import { test, expect, paymentBody } from "../../fixtures";
import {
  getLogValue,
  make as makeAppearanceLogger,
} from "../../../src/Utilities/AppearanceLogger.bs.js";
import {
  logIgnored,
  sanitizeVariables,
  warnIgnored,
} from "../../../src/Utilities/StyleSanitizer.bs.js";

interface LogEvent {
  event_name: string;
  value: string;
  log_type: string;
  category: string;
  source: string;
}

const recordLogs = async (context: BrowserContext) => {
  const events: LogEvent[] = [];
  await context.exposeBinding("recordLogs", (_source, data: string) => {
    events.push(...(JSON.parse(data) as LogEvent[]));
  });
  await context.addInitScript(() => {
    Object.defineProperty(navigator, "sendBeacon", {
      value: (_url: string, data: string) => {
        (window as any).recordLogs(data);
        return true;
      },
    });
  });
  return events;
};

const flushLogs = (page: Page) =>
  Promise.all(
    page.frames().map((frame) =>
      frame
        .evaluate(() => {
          window.dispatchEvent(new Event("beforeunload"));
        })
        .catch(() => undefined),
    ),
  );

const makeRecorder = () => {
  const calls: unknown[][] = [];
  const record = (...args: unknown[]) => {
    calls.push(args);
  };
  return { calls, logger: { setLogInfo: record, setLogError: record } as any };
};

const parse = (value: string | undefined) => JSON.parse(value ?? "null");

test.describe("Appearance logging @hermetic-only", () => {
  test("records only the appearance and fonts the merchant passed", () => {
    const options = {
      clientSecret: "pay_1_secret_2",
      sdkAuthorization: "token",
      appearance: { theme: "midnight", rules: { ".Input": { color: "red" } } },
      fonts: [{ cssSrc: "https://fonts.googleapis.com/css2?family=Roboto" }],
    };
    expect(parse(getLogValue(options, "create"))).toEqual({
      trigger: "create",
      appearance: options.appearance,
      fonts: options.fonts,
    });
    expect(getLogValue({ clientSecret: "x" }, "create")).toBeUndefined();
  });

  test("shortens embedded data and long strings without changing the input", () => {
    const options = {
      appearance: {
        rules: {
          ".Tab": {
            backgroundImage: `url("data:image/png;base64,${"A".repeat(5000)}")`,
            fontFamily: "a".repeat(5000),
          },
        },
      },
      fonts: [
        { family: "Brand", src: `data:font/woff2;base64,${"A".repeat(5000)}` },
      ],
    };
    const before = structuredClone(options);
    const logged = parse(getLogValue(options, "create"));
    expect(logged.appearance.rules[".Tab"].backgroundImage).toBe(
      'url("data:image/png...")',
    );
    expect(logged.appearance.rules[".Tab"].fontFamily).toBe(
      `${"a".repeat(300)}...`,
    );
    expect(logged.fonts[0].src).toBe("data:font/woff2...");
    expect(options).toEqual(before);
  });

  test("removes query strings from URLs except Google Fonts", () => {
    const googleFont =
      "https://fonts.googleapis.com/css2?family=Roboto&display=swap";
    const value = getLogValue(
      {
        appearance: {
          rules: {
            ".Tab": {
              color: "#fff",
              backgroundImage:
                'url("https://example.com/a.png?token=secret"), url(/b.png?token=secret) no-repeat',
            },
          },
        },
        fonts: [
          { cssSrc: googleFont },
          { cssSrc: "https://example.com/a.css?token=secret" },
          { family: "Brand", src: "/fonts/a.woff2?token=secret" },
        ],
      },
      "create",
    );
    expect(value).not.toContain("secret");
    const logged = parse(value);
    expect(logged.appearance.rules[".Tab"]).toEqual({
      color: "#fff",
      backgroundImage:
        'url("https://example.com/a.png"), url(/b.png) no-repeat',
    });
    expect(logged.fonts).toEqual([
      { cssSrc: googleFont },
      { cssSrc: "https://example.com/a.css" },
      { family: "Brand", src: "/fonts/a.woff2" },
    ]);

    const { calls, logger } = makeRecorder();
    warnIgnored("font", "https://example.com/b.css?token=secret");
    logIgnored(logger);
    expect(parse(calls[0][0] as string)).toEqual({
      fonts: ["https://example.com/b.css"],
    });
  });

  test("each ignored style is printed to the console once", () => {
    const printed: string[] = [];
    const original = console.warn;
    console.warn = (message: string) => {
      printed.push(message);
    };
    try {
      warnIgnored("selector", ".Printed[value]");
      warnIgnored("selector", ".Printed[value]");
      logIgnored(makeRecorder().logger);
      warnIgnored("selector", ".Printed[value]");
    } finally {
      console.warn = original;
    }
    expect(printed).toHaveLength(1);
  });

  test("caps the size of a very large appearance", () => {
    const rules = Object.fromEntries(
      Array.from({ length: 2000 }, (_, i) => [`.Rule${i}`, { color: "red" }]),
    );
    const value = getLogValue({ appearance: { rules } }, "create")!;
    expect(value.length).toBeLessThan(20_000);
    const logged = parse(value);
    expect(logged.trigger).toBe("create");
    expect(logged.isTruncated).toBe(true);
    expect(logged.preview).toContain(".Rule0");
  });

  test("never throws on an appearance that cannot be serialised", () => {
    const appearance: Record<string, unknown> = {};
    appearance.self = appearance;
    const { calls, logger } = makeRecorder();
    expect(() =>
      makeAppearanceLogger(logger)({ appearance } as any, "create"),
    ).not.toThrow();
    expect(calls).toHaveLength(0);
  });

  test("logs an unchanged appearance once", () => {
    const { calls, logger } = makeRecorder();
    const log = makeAppearanceLogger(logger);
    log({ appearance: { theme: "soft" } }, "create");
    log({ appearance: { theme: "soft" } }, "update");
    log({ locale: "fr" }, "update");
    expect(calls).toHaveLength(1);
    log({ appearance: { theme: "charcoal" } }, "update");
    expect(calls).toHaveLength(2);
  });

  test("ignored styles are combined into one log and reported once", () => {
    const { calls, logger } = makeRecorder();
    sanitizeVariables({ colorText: "red } .other { color: blue" });
    warnIgnored("selector", ".Input[value]");
    warnIgnored("selector", ".Input[value]");
    warnIgnored("font", "f".repeat(500));
    logIgnored(logger);
    logIgnored(logger);
    warnIgnored("selector", ".Input[value]");
    logIgnored(logger);
    expect(calls).toHaveLength(1);
    expect(parse(calls[0][0] as string)).toEqual({
      variables: ["colorText"],
      selectors: [".Input[value]"],
      fonts: [`${"f".repeat(100)}...`],
    });

    for (let i = 0; i < 80; i++) warnIgnored("declaration", `.Rule${i} color`);
    logIgnored(logger);
    const large = parse(calls[1][0] as string);
    expect(large.declarations).toHaveLength(50);
    expect(large.omittedCount).toBe(30);
  });

  test("the SDK sends both logs for a merchant appearance", async ({
    checkout,
    context,
    page,
  }) => {
    const events = await recordLogs(context);
    const intent = await checkout.open({
      body: paymentBody(),
      waitForReady: true,
    });
    await page.evaluate((clientSecret) => {
      const node = document.createElement("div");
      node.id = "logged-payment";
      document.body.appendChild(node);
      const w = window as any;
      w.loggedElements = w.HyperMethod.elements({
        clientSecret,
        fonts: [{ cssSrc: "https://example.com/brand.css" }],
        appearance: {
          variables: { colorText: "url(https://example.com/a.png)" },
          rules: {
            ".Label": {
              color: "rgb(1, 2, 3)",
              backgroundImage: "url(https://example.com/a.png)",
            },
            ".Input[data-x]": { color: "red" },
            input: { color: "red" },
            "#id": { color: "red" },
            ".Tab": "red",
            ".Block": { fontSize: 14 },
          },
        },
      });
      w.loggedElements.create("payment", {}).mount("#logged-payment");
    }, intent.clientSecret);

    const named = (name: string) =>
      events.filter(
        (event) =>
          event.event_name === name &&
          ["HYPER_LOADER", "HYPER_PAYMENT"].includes(event.source),
      );
    const waitFor = (name: string, text: string) =>
      expect
        .poll(
          async () => {
            await flushLogs(page);
            return named(name).filter((event) => event.value.includes(text))
              .length;
          },
          { timeout: 30_000 },
        )
        .toBe(1);

    await waitFor("APPEARANCE_PROVIDED", "data-x");
    const provided = named("APPEARANCE_PROVIDED").find((event) =>
      event.value.includes("data-x"),
    )!;
    expect(provided).toMatchObject({
      log_type: "INFO",
      category: "MERCHANT_EVENT",
      source: "HYPER_LOADER",
    });
    expect(provided.value).not.toContain(intent.clientSecret);
    expect(JSON.parse(provided.value).trigger).toBe("create");

    await waitFor("APPEARANCE_STYLE_IGNORED", "data-x");
    const ignored = named("APPEARANCE_STYLE_IGNORED").find((event) =>
      event.value.includes("data-x"),
    )!;
    expect(ignored).toMatchObject({
      log_type: "WARNING",
      category: "USER_ERROR",
    });
    const ignoredStyles = JSON.parse(ignored.value);
    ignoredStyles.selectors.sort();
    ignoredStyles.declarations.sort();
    expect(ignoredStyles).toEqual({
      variables: ["colorText"],
      declarations: [".Block fontSize", ".Label backgroundImage"],
      selectors: ["#id", ".Input[data-x]", ".Tab", "input"],
      fonts: ["https://example.com/brand.css"],
    });

    await page.evaluate(() =>
      (window as any).loggedElements.update({
        appearance: { rules: { ".Tab[data-y]": { color: "red" } } },
      }),
    );
    await waitFor("APPEARANCE_PROVIDED", "data-y");
    await waitFor("APPEARANCE_STYLE_IGNORED", "data-y");
    const updated = named("APPEARANCE_PROVIDED").find((event) =>
      event.value.includes("data-y"),
    )!;
    expect(JSON.parse(updated.value).trigger).toBe("update");
  });
});
