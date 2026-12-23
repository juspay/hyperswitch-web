import {
  test,
  expect,
  paymentBody,
  PAYMENT_ELEMENT_IFRAME,
} from "../../fixtures";
import { SDK_URL } from "../../fixtures/env";
import cssReference from "../../fixtures/css-functions.json";
import cssProperties from "../../fixtures/css-properties.json";
import {
  allowedFunctions,
  isSafeProperty,
  isSafeSelector,
  isSafeValue,
  sanitizeFont,
  sanitizeRules,
  sanitizeValue,
  sanitizeVariables,
} from "../../../src/Utilities/StyleSanitizer.bs.js";
import * as BrutalTheme from "../../../src/BrutalTheme.bs.js";
import * as BubblegumTheme from "../../../src/BubblegumTheme.bs.js";
import * as CharcoalTheme from "../../../src/CharcoalTheme.bs.js";
import * as DefaultTheme from "../../../src/DefaultTheme.bs.js";
import * as MidnightTheme from "../../../src/MidnightTheme.bs.js";
import * as NoTheme from "../../../src/NoTheme.bs.js";
import * as SoftTheme from "../../../src/SoftTheme.bs.js";

const themes = {
  BrutalTheme,
  BubblegumTheme,
  CharcoalTheme,
  DefaultTheme,
  MidnightTheme,
  NoTheme,
  SoftTheme,
};

test.describe("Style sanitizer helpers @hermetic-only", () => {
  for (const [name, theme] of Object.entries(themes)) {
    test(`${name} passes unchanged`, () => {
      const rules = theme.defaultRules(theme.default) as Record<
        string,
        Record<string, string>
      >;
      for (const [selector, declarations] of Object.entries(rules)) {
        expect(isSafeSelector(selector), selector).toBe(true);
        for (const [property, value] of Object.entries(declarations)) {
          expect(isSafeProperty(property), property).toBe(true);
          expect(isSafeValue(value), value).toBe(true);
        }
      }
    });
  }

  test("accepts class, state, list and descendant selectors", () => {
    for (const selector of [
      ".Input",
      ".Input--invalid:focus",
      ".Input::placeholder",
      ".Input:-webkit-autofill",
      ".Tab:hover, .Tab--selected:hover",
      ".Tab .TabLabel",
      ".Tab > svg",
      ".Tab:not(.Tab--selected)",
      ".Tab:nth-child(2n + 1)",
      ".Tab:has(.TabIcon)",
      ".Tab:has(> .TabIcon, > .TabLabel)",
      ".Tab:has(.TabIcon, + .Tab)",
      ".Tab #icon",
      ".Prüfung",
      ".Input::-webkit-inner-spin-button",
      ":hover",
      "::placeholder",
    ]) {
      expect(isSafeSelector(selector), selector).toBe(true);
    }
  });

  test("rejects selectors outside the supported grammar", () => {
    for (const selector of [
      ".Input[value]",
      ".Input[type='tel']",
      ".Tab, input[name]",
      ".Tab:not([disabled])",
      ".Tab:has([disabled])",
      ".Tab:unknown-state",
      ".Tab:not(.a",
      ".Tab { } .Input",
      ".Tab/**/",
      ".Tab\\5b",
      "@import",
      "",
      ".Tab,",
      ".Tab >",
      ".Tab ~ ",
      ".Tab,,.Label",
      ".Tab > > .Label",
      ".Tab >, .Label",
      "..Tab",
      ".Tab#",
      ".Tab:not()",
      ".Tab:not(.Label,)",
    ]) {
      expect(isSafeSelector(selector), selector).toBe(false);
    }
  });

  test("accepts common theming values", () => {
    for (const value of [
      "",
      "#fff",
      "1px solid rgba(0, 0, 0, 0.1)",
      "0 1px 1px rgb(0 0 0 / 3%),\n  0 3px 6px rgb(0 0 0 / 2%)",
      "calc((100% - 4px) / 2)",
      "var(--brand, #000)",
      "linear-gradient(90deg, #fff 0%, #000 100%)",
      '"Open Sans", sans-serif',
      '"a;b@c"',
      "round(1.5px, 1px)",
      "[start] 1fr [end]",
      "circle(50%)",
      "-webkit-linear-gradient(top, #fff, #000)",
      'url("data:image/png;base64,AA==") no-repeat',
      "url(data:image/svg+xml;base64,AA==)",
      "url(data:image/png,a),url(data:image/png,b) , url('data:image/png,c')",
      "red !important",
      '"a > b"',
      '"{x}"',
      '"\\2713"',
      '"\\201C a \\201D"',
      `url("data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg'/>")`,
    ]) {
      expect(isSafeValue(value), value).toBe(true);
    }
  });

  test("trailing semicolons are removed instead of dropping the value", () => {
    for (const [value, expected] of [
      ["red;", "red"],
      ["red ; ", "red"],
      ["14px;;\n", "14px"],
      ["red !important;", "red !important"],
      ['"a;"', '"a;"'],
      ["red", "red"],
    ]) {
      expect(sanitizeValue(value), value).toBe(expected);
    }
    for (const value of ["red; color: blue;", "red };", '"open;', "red\\;"]) {
      expect(sanitizeValue(value), value).toBeUndefined();
    }
    expect(sanitizeVariables({ colorPrimary: "#123456;" })).toEqual({
      colorPrimary: "#123456",
    });
  });

  test("rejects values that load resources or leave the declaration", () => {
    for (const value of [
      "url(https://example.com/a.png)",
      "URL(https://example.com/a.png)",
      "u\\72l(https://example.com/a.png)",
      "image-set('https://example.com/a.png' 1x)",
      "attr(value)",
      "url(data:text/css,a)",
      'url(\u00a0"data:image/png,a) url(https://example.com/a.png) ")',
      "url(data:image/png,a), url(https://example.com/a.png)",
      `" url("data:image/png;url(https://example.com/a.png)" ) "`,
      `' url('data:image/png;url(https://example.com/a.png)' ) '`,
      `/* " */ url(https://example.com/a.png) /* " */`,
      "red; color: blue",
      "red } .Input { color: blue",
      "red /* note */",
      "rgb(0, 0, 0",
      "red)",
      "[a",
      "a]",
      "([)]",
      '"open',
      "\\72 ed",
      "url(data:image/png,a\\)",
      'url("data:image/png,a\\"b")',
      '"a\\"',
      '"a\\\\"',
      '"a\\\n"',
      '"a\\" } .other { color: red "',
      '"a" } .other { content: "b"',
      '"a\n } .other { color: red"',
      "red < blue",
      "aurl(data:image/png,a)",
      "1pxurl(data:image/png,a)",
      "\u00a0url(data:image/png,a)",
      'aurl("data:image/png,a")',
    ]) {
      expect(isSafeValue(value), value).toBe(false);
    }
  });

  test("every known CSS function is allowed or deliberately blocked", () => {
    const blocked = [
      "-webkit-image-set",
      "attr",
      "change",
      "click",
      "content",
      "control-value",
      "cross-fade",
      "cross-origin",
      "cycle",
      "dblclick",
      "element",
      "fade",
      "filter",
      "first-valid",
      "focusin",
      "focusout",
      "ident",
      "if",
      "image",
      "image-set",
      "input",
      "integrity",
      "interpolate",
      "keypress",
      "layer",
      "media",
      "paint",
      "param",
      "pointer",
      "pointerdown",
      "pointerenter",
      "pointerleave",
      "pointerup",
      "referrer-policy",
      "running",
      "snap-block",
      "snap-inline",
      "src",
      "string",
      "supports",
      "target-counter",
      "target-counters",
      "target-text",
      "type",
      "url",
      "url-pattern",
      "wcag2",
    ];
    expect(
      cssReference.functions.filter((name) => !allowedFunctions.includes(name)),
    ).toEqual(blocked);
  });

  test("property names must be on the allowlist", () => {
    for (const property of [
      "color",
      "boxShadow",
      "-webkit-font-smoothing",
      "-webkitTextFillColor",
      "--brand",
      "Color",
      "BackgroundColor",
      "Background-Color",
      "font-Size",
      "FONT-SIZE",
      "WebkitTextFillColor",
    ]) {
      expect(isSafeProperty(property), property).toBe(true);
    }
    for (const property of [
      "",
      "color:red",
      "a b",
      "color}",
      "input[value]",
      "fieldSizing",
      "field-sizing",
      "FIELD-SIZING",
      "FieldSizing",
      "Field-Sizing",
      "field-Sizing",
      "WebkitUserModify",
      "-color",
      "-webkit-field-sizing",
      "unknown-property",
    ]) {
      expect(isSafeProperty(property), property).toBe(false);
    }
  });

  test("every known CSS property is allowed or deliberately blocked", () => {
    const blocked = [
      "-moz-binding",
      "-moz-user-modify",
      "-webkit-user-modify",
      "animation-timeline",
      "field-sizing",
      "frame-sizing",
      "input-security",
      "pointer-timeline",
      "pointer-timeline-axis",
      "pointer-timeline-name",
      "scroll-timeline",
      "scroll-timeline-axis",
      "scroll-timeline-name",
      "text-fit",
      "timeline-scope",
      "timeline-trigger",
      "timeline-trigger-activation-range",
      "timeline-trigger-activation-range-end",
      "timeline-trigger-activation-range-start",
      "timeline-trigger-active-range",
      "timeline-trigger-active-range-end",
      "timeline-trigger-active-range-start",
      "timeline-trigger-name",
      "timeline-trigger-range",
      "timeline-trigger-source",
      "view-timeline",
      "view-timeline-axis",
      "view-timeline-inset",
      "view-timeline-name",
    ];
    expect(
      cssProperties.properties.filter((name) => !isSafeProperty(name)),
    ).toEqual(blocked);
  });

  test("rejected rules are removed before they can replace theme defaults", () => {
    expect(
      sanitizeRules({
        ".Input": {
          border: "2px solid red /* note */",
          color: "red;",
          fontSize: 14,
          margin: null,
        },
        ".Tab": "red",
        ".Label": null,
        ".Input[value]": { color: "red" },
        input: { color: "red" },
      }),
    ).toEqual({
      ".Input": { color: "red", margin: null },
      ".Label": null,
    });
  });

  test("unsafe appearance variables are dropped so defaults apply", () => {
    expect(
      sanitizeVariables({
        colorPrimary: "#123456",
        colorTextSecondary: "red } .other { color: blue",
      }),
    ).toEqual({ colorPrimary: "#123456" });
  });

  test("fonts load only from Google Fonts or the SDK host", () => {
    const sdkUrl = "https://sdk.example/web/index.html";
    const font = {
      cssSrc: "",
      family: "Brand Sans",
      src: "https://fonts.gstatic.com/s/a.woff2",
      weight: "400",
    };
    for (const patch of [
      {},
      { src: "https://sdk.example/fonts/a.woff2" },
      { src: "/fonts/a.woff2" },
      {
        cssSrc:
          "https://fonts.googleapis.com/css2?family=IBM+Plex+Sans:wght@400;600&display=swap",
      },
      { cssSrc: "//fonts.googleapis.com/css2?family=Roboto" },
      { cssSrc: "/fonts/brand.css" },
      {
        cssSrc:
          "https://fonts.googleapis.com/css2?family=Open Sans:wght@400;600",
      },
    ]) {
      const candidate = { ...font, ...patch };
      expect(sanitizeFont(candidate, sdkUrl)).toEqual(candidate);
    }
    const cssSrc = "https://fonts.googleapis.com/css2?family=Roboto";
    expect(
      sanitizeFont({ ...font, cssSrc: ` ${cssSrc}\n` }, sdkUrl)?.cssSrc,
    ).toBe(cssSrc);
    expect(sanitizeFont({ ...font, weight: '4"00' }, sdkUrl)?.weight).toBe("");
    for (const patch of [
      { family: 'A"; } .other {' },
      { family: "" },
      { src: "https://fonts.gstatic.com/a) } .other {" },
      { src: 'https://fonts.gstatic.com/a"b' },
      { src: "https://fonts.gstatic.com/a?\\" },
      { src: "https://example.com/a.woff2" },
      { src: "https://fonts.gstatic.com.example.com/a.woff2" },
      { src: "https://fonts.gstatic.com@example.com/a.woff2" },
      { src: "//example.com/a.woff2" },
      { src: "javascript:void" },
      { src: "data:font/woff2;base64,AA==" },
      { src: "" },
      { cssSrc: "https://example.com/brand.css" },
      { cssSrc: "https://fonts.googleapis.com.example.com/brand.css" },
      { cssSrc: "https://fonts.googleapis.com@example.com/brand.css" },
      { cssSrc: "data:text/css,a" },
    ]) {
      expect(
        sanitizeFont({ ...font, ...patch }, sdkUrl),
        JSON.stringify(patch),
      ).toBeUndefined();
    }
  });

  test("the payment iframe injects only sanitized appearance and fonts", async ({
    checkout,
    page,
    sdk,
  }) => {
    await checkout.open({ body: paymentBody(), waitForReady: true });
    const payload = JSON.stringify({
      metadata: {
        config: {
          fonts: [
            {
              family: "Brand Sans",
              src: "https://fonts.gstatic.com/s/a.woff2",
              weight: "700",
            },
            {
              family: "Unweighted Sans",
              src: "https://fonts.gstatic.com/s/b.woff2",
            },
            {
              family: "Rejected Sans",
              src: "https://fonts.gstatic.com/a) } .other {",
            },
            { cssSrc: "https://example.com/brand.css" },
          ],
          appearance: {
            variables: {
              colorPrimary: "rgb(1, 2, 3)",
              colorText: "red } .rejected-variable { color: red",
            },
            rules: {
              ".kept-rule": {
                color: "rgb(4, 5, 6);",
                backgroundImage: "url(https://example.com/a.png)",
                fieldSizing: "content",
              },
              ".rejected-rule[value]": { color: "red" },
              ".Input": { border: "2px solid red /* note */" },
              ".kept-rule:hover": { borderRadius: "7px" },
            },
          },
        },
      },
    });
    await page.locator(PAYMENT_ELEMENT_IFRAME).evaluate((el, payload) => {
      const iframe = el as HTMLIFrameElement;
      iframe.contentWindow!.postMessage(payload, new URL(iframe.src).origin);
    }, payload);

    const style = sdk.paymentElement.locator("#mystyle");
    await expect
      .poll(() => style.evaluate((el) => el.textContent))
      .toContain(".kept-rule {color:rgb(4, 5, 6)}");
    const css = await style.evaluate((el) => el.textContent ?? "");
    expect(css).toContain(".kept-rule:hover {border-radius:7px}");
    expect(css).toContain("rgb(1, 2, 3)");
    expect(css).toMatch(/\.Input \{[^}]*border:1px solid/);
    expect(css).not.toContain("rejected");
    expect(css).not.toContain("url(");
    expect(css).not.toContain("sizing");
    await expect(
      sdk.paymentElement.locator('link[href*="example.com"]'),
    ).toHaveCount(0);

    const styles = await sdk.paymentElement
      .locator("style")
      .evaluateAll((els) => els.map((el) => el.textContent).join("\n"));
    expect(styles).toMatch(/"Brand Sans";[^}]*font-weight: 700;/);
    expect(styles).toMatch(/"Unweighted Sans";(?![^}]*font-weight)/);
    expect(styles).not.toContain("Rejected Sans");
  });

  test("individual card elements inject only sanitized options.style", async ({
    checkout,
    page,
  }) => {
    const intent = await checkout.open({
      body: paymentBody(),
      waitForReady: true,
    });
    await page.evaluate((clientSecret) => {
      const node = document.createElement("div");
      node.id = "style-card";
      document.body.appendChild(node);
      type Hyper = {
        elements(options: object): {
          create(type: string, options: object): { mount(id: string): void };
        };
      };
      (window as unknown as { HyperMethod: Hyper }).HyperMethod.elements({
        clientSecret,
      })
        .create("cardNumber", {
          style: {
            empty: {
              color: "rgb(1, 2, 3)",
              backgroundImage: "url(https://example.com/a.png)",
              ":hover": { color: "rgb(4, 5, 6)" },
              ".rejected[value]": { color: "red" },
            },
          },
        })
        .mount("#style-card");
    }, intent.clientSecret);
    const style = page
      .frameLocator("#orca-payment-element-iframeRef-style-card")
      .locator("#widgetstyle");
    await expect
      .poll(() => style.evaluate((el) => el.textContent))
      .toBe(
        ".input-empty {color:rgb(1, 2, 3)} .input-empty:hover {color:rgb(4, 5, 6)}",
      );
  });

  test("the fullscreen loader keeps theme defaults for rejected rules", async ({
    checkout,
    page,
  }) => {
    await checkout.open({ body: paymentBody(), waitForReady: true });
    await page.evaluate((src) => {
      const iframe = document.createElement("iframe");
      iframe.id = "test-loader";
      window.addEventListener("message", (event) => {
        if (event.source !== iframe.contentWindow) return;
        if (!JSON.stringify(event.data).includes("iframeMountedCallback"))
          return;
        iframe.contentWindow!.postMessage(
          JSON.stringify({
            fullScreenIframeMounted: true,
            options: {},
            appearance: {
              rules: {
                ".Loader--fullscreen": {
                  backgroundColor: "red /* note */",
                  opacity: "0.5",
                },
              },
            },
          }),
          new URL(src).origin,
        );
      });
      iframe.src = `${src}&parentOrigin=${encodeURIComponent(location.origin)}`;
      document.body.appendChild(iframe);
    }, `${SDK_URL}/fullscreenIndex.html?fullscreenType=paymentloader`);
    const style = page.frameLocator("#test-loader").locator("#loaderstyle");
    await expect
      .poll(() => style.evaluate((el) => el.textContent))
      .toMatch(
        /\.Loader--fullscreen \{background-color:rgba\([^}]*opacity:0\.5/,
      );
  });
});
