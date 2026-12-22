import type { Page } from "@playwright/test";
import { test, expect, testIds, stripeCards } from "../../fixtures";
import { CLIENT_BASE_URL, SDK_URL } from "../../fixtures/env";

test.use({
  launchOptions: { args: ["--disable-features=LocalNetworkAccessChecks"] },
});

const cardNo = stripeCards.successCard.cardNo;
const vaultSrc = `${SDK_URL}/index.html?componentName=paymentMethodsSDK&surfaceFamily=vault`;

declare global {
  interface Window {
    received: string[];
    initVault: () => void;
    submitVault: () => void;
  }
}

// The parent page mounts the vault frame itself and asks for raw mode, as
// script on a merchant page could, then types a card number and submits.
async function tryRawModeFrom(
  page: Page,
  parentUrl: string,
  publishableKey: string,
) {
  await page.route(parentUrl, (route) =>
    route.fulfill({ contentType: "text/html", body: "<body></body>" }),
  );
  await page.goto(parentUrl);
  await page.evaluate(
    ({ src, publishableKey }) => {
      window.received = [];
      addEventListener("message", (event) => {
        window.received.push(
          typeof event.data === "string"
            ? event.data
            : JSON.stringify(event.data),
        );
      });
      const frame = document.createElement("iframe");
      frame.id = "vault";
      frame.src = src;
      frame.style.height = "400px";
      document.body.appendChild(frame);
      const vaultOrigin = new URL(src).origin;
      window.initVault = () =>
        frame.contentWindow!.postMessage(
          JSON.stringify({
            paymentElementCreate: true,
            iframeId: "vault",
            publishableKey,
            options: {},
            paymentOptions: {},
            sdkSessionId: "vault-raw-mode",
            isSavedCardCvcFlow: false,
            cardCollectionMode: "raw",
            cardFlowType: "payment",
          }),
          vaultOrigin,
        );
      window.submitVault = () =>
        frame.contentWindow!.postMessage(
          JSON.stringify({ doSubmit: true }),
          vaultOrigin,
        );
    },
    { src: vaultSrc, publishableKey },
  );

  // The frame may not be listening yet, so repeat the init until it answers.
  await expect
    .poll(async () => {
      await page.evaluate(() => window.initVault());
      return page.evaluate(() =>
        window.received.some((m) => m.includes('"iframeId":"vault"')),
      );
    })
    .toBe(true);

  const cardNumber = page
    .frameLocator("#vault")
    .getByTestId(testIds.cardNoInputTestId);
  const hasCardForm = await cardNumber
    .waitFor({ timeout: 5000 })
    .then(() => true)
    .catch(() => false);
  if (hasCardForm) await cardNumber.fill(cardNo);
  await page.evaluate(() => window.submitVault());
}

const messagesWithCardNumber = (page: Page) =>
  page.evaluate(
    (cardNo) =>
      window.received.filter((m) => m.replace(/\s/g, "").includes(cardNo)),
    cardNo,
  );

test.describe("Vault raw card mode @hermetic-only", () => {
  test.afterEach(async ({ page }) => {
    await page.unrouteAll({ behavior: "wait" });
  });

  test("a foreign parent cannot turn on raw mode and read the card number", async ({
    page,
    credentials,
  }) => {
    await tryRawModeFrom(
      page,
      `${CLIENT_BASE_URL}/vault-raw-mode-host.html`,
      credentials.publishableKey,
    );
    await page.waitForTimeout(2000);
    expect(await messagesWithCardNumber(page)).toEqual([]);
  });

  test("the SDK's own frame still receives the raw card number", async ({
    page,
    credentials,
  }) => {
    await tryRawModeFrom(
      page,
      `${SDK_URL}/vault-raw-mode-host.html`,
      credentials.publishableKey,
    );
    await expect
      .poll(async () => (await messagesWithCardNumber(page)).length)
      .toBeGreaterThan(0);
  });
});
