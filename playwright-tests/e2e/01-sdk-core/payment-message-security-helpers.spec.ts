// Pure helper checks use the existing Playwright runner without browser fixtures.
import { test, expect } from "@playwright/test";
// Compiled ReScript, produced by the suite's existing re:build step.
import {
  isExpectedSender,
  httpUrl,
  isReturnDestination,
  isSafeNavigationUrl,
} from "../../../src/Utilities/PaymentMessageSecurity.bs.js";

test.describe("Payment message security helpers @hermetic-only", () => {
  test("a trusted origin cannot authenticate a different window", () => {
    const expectedWindow = {};
    expect(
      isExpectedSender(
        expectedWindow,
        "https://sdk.example",
        {},
        "https://sdk.example",
      ),
    ).toBe(false);
    expect(
      isExpectedSender(
        expectedWindow,
        "https://sdk.example",
        expectedWindow,
        "https://attacker.example",
      ),
    ).toBe(false);
    expect(
      isExpectedSender(
        expectedWindow,
        "https://sdk.example",
        expectedWindow,
        "https://sdk.example",
      ),
    ).toBe(true);
  });

  test("uninitialized, wildcard and opaque origins fail closed", () => {
    const source = {};
    for (const origin of ["", "*", "null"]) {
      expect(isExpectedSender(source, origin, source, origin), origin).toBe(
        false,
      );
    }
  });

  test("redirects reject executable schemes, relative URLs and embedded credentials", () => {
    for (const url of [
      "javascript:alert(1)",
      "data:text/html,hello",
      "//merchant.example/return",
      "/return",
      "https://merchant.example@attacker.example/return",
      "https://user:password@merchant.example/return",
      "not a URL",
    ]) {
      expect(httpUrl(url), url).toBeUndefined();
    }
    expect(httpUrl("https://merchant.example/return")?.href).toBe(
      "https://merchant.example/return",
    );
    expect(httpUrl("http://localhost:9160/return")?.origin).toBe(
      "http://localhost:9160",
    );
  });

  test("SDK redirects block script and local-content schemes and unparseable URLs", () => {
    const base = "https://merchant.example/checkout/pay";
    for (const url of [
      "javascript:alert(1)",
      "JaVaScRiPt:alert(1)",
      " javascript:alert(1)",
      "\u0000javascript:alert(1)",
      "\u001fjavascript:alert(1)",
      "java\tscript:alert(1)",
      "java\nscript:alert(1)",
      "javascript\r:alert(1)",
      "data:text/html,<script>alert(1)</script>",
      "vbscript:msgbox(1)",
      "blob:https://merchant.example/0f1e2d",
      "file:///etc/passwd",
      "http://[",
      "https://",
    ]) {
      expect(isSafeNavigationUrl(url, base), JSON.stringify(url)).toBe(false);
    }
  });

  test("SDK redirects still allow http(s), relative URLs, an empty string and app deep links", () => {
    const base = "https://merchant.example/checkout/pay";
    for (const url of [
      "https://merchant.example/return?status=succeeded",
      "https://acs.bank.example/3ds",
      "http://localhost:9160/return",
      "/return",
      "return",
      "?status=succeeded",
      "#done",
      "",
      "myapp://checkout/done",
      "upi://pay?pa=merchant@upi",
      "intent://pay#Intent;scheme=upi;end",
      "myapp://user@host/x",
      "https://user:pw@staging.example/return",
      // Lookalikes are relative paths, so they never run as script.
      "javascript%3Aalert(1)",
    ]) {
      expect(isSafeNavigationUrl(url, base), JSON.stringify(url)).toBe(true);
    }
    // Browsers keep a page's credentials in document.baseURI, so relative URLs inherit them.
    for (const url of ["/return", "?a=1", ""]) {
      expect(
        isSafeNavigationUrl(url, "https://user:pw@staging.example/pay"),
        JSON.stringify(url),
      ).toBe(true);
    }
  });

  test("CVC completion preserves the configured destination while allowing payment query parameters", () => {
    const configured = "https://merchant.example/order/return?order=123";
    expect(
      isReturnDestination(
        "https://merchant.example/order/return?order=123&status=succeeded",
        configured,
      ),
    ).toBe(true);
    for (const url of [
      "https://attacker.example/order/return",
      "https://merchant.example.attacker.example/order/return",
      "http://merchant.example/order/return",
      "https://merchant.example:8443/order/return",
      "https://merchant.example/other",
      "javascript:alert(1)",
      "https://merchant.example/order/return?order=999",
      "https://merchant.example/order/return?status=succeeded",
      "https://merchant.example/order/return?order=123&next=https://attacker.example",
      "https://merchant.example/order/return?order=123#changed",
    ]) {
      expect(isReturnDestination(url, configured), url).toBe(false);
    }
    expect(
      isReturnDestination(
        "https://merchant.example/order/return?order=123&status=succeeded#receipt",
        `${configured}#receipt`,
      ),
    ).toBe(true);
  });

  test("CVC completion keeps configured app deep links and rejects executable schemes", () => {
    const configured = "myapp://checkout/done?order=123";
    expect(
      isReturnDestination(
        "myapp://checkout/done?order=123&payment_id=pay_1&status=succeeded",
        configured,
      ),
    ).toBe(true);
    for (const url of [
      "otherapp://checkout/done?order=123",
      "myapp://attacker/done?order=123",
      "myapp://checkout/other?order=123",
      "https://checkout/done?order=123",
    ]) {
      expect(isReturnDestination(url, configured), url).toBe(false);
    }
    const withCredentials = "https://user:pw@merchant.example/return";
    expect(isReturnDestination(withCredentials, withCredentials)).toBe(true);
    expect(
      isReturnDestination(withCredentials, "https://merchant.example/return"),
    ).toBe(false);
    for (const url of [
      "javascript:alert(1)",
      "data:text/html,hello",
      "vbscript:msgbox(1)",
      "blob:https://merchant.example/id",
      "file:///etc/passwd",
    ]) {
      expect(isReturnDestination(url, url), url).toBe(false);
    }
  });
});
