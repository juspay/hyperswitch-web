// Cryptopay crypto payment (crypto / crypto_currency, redirect_to_url).
//
// Hermetic-capable: the SDK half (Crypto offered, confirm body, navigation to
// next_action.redirect_to_url) runs against
// recordings/04-alternative-payments/01-crypto.json, which redirects to a
// stubbed hosted-business-sandbox.cryptopay.me invoice page.
//
// Live: the payment test is a known environment failure and is marked fixme
// (reported as skipped with the reason below) rather than failing.
import {
  test,
  expect,
  paymentBody,
  connectorEnum,
  expectCheckoutTitle,
  expectConfirmRequest,
  expectPaymentElementLoaded,
  expectRedirectedTo,
  payAndCaptureConfirm,
} from "../../fixtures";

const CRYPTOPAY_NO_REDIRECT =
  "Known sandbox failure: the Cryptopay connector on sandbox never redirects to " +
  "hosted-business-sandbox.cryptopay.me/invoices, so this redirect cannot be verified live. " +
  "The SDK half is covered by the hermetic tier.";

test.describe("Cryptopay crypto payment flow", () => {
  test.beforeEach(async ({ checkout, credentials }) => {
    await checkout.open({
      body: paymentBody({
        profile_id: credentials.profileId(connectorEnum.CRYPTOPAY),
      }),
    });
  });

  test("title rendered correctly", async ({ page }) => {
    await expectCheckoutTitle(page);
  });

  test("orca-payment-element iframe loaded", async ({ page, sdk }) => {
    await expectPaymentElementLoaded(page, sdk);
  });

  test("should complete the crypto payment successfully", async ({
    page,
    sdk,
    hermetic,
  }) => {
    test.fixme(!hermetic.enabled, CRYPTOPAY_NO_REDIRECT);

    await sdk.selectPaymentMethodOrSkip("Crypto");
    await expect(sdk.paymentElement.getByText(/Bitpont/)).toHaveCount(0);
    const confirm = await payAndCaptureConfirm(page, sdk, hermetic);
    expectConfirmRequest(confirm, {
      payment_method: "crypto",
      payment_method_type: "crypto_currency",
      payment_method_data: { crypto: {} },
    });
    expect(confirm.request.payment_experience).toBe("redirect_to_url");
    await expectRedirectedTo(
      page,
      hermetic,
      /hosted-business-sandbox\.cryptopay\.me\/invoices/,
      confirm,
    );
  });
});

const notice = "Need USDC on Ethereum? Fees may apply. Return here to pay.";

for (const [condition, options] of [
  ["the fee notice is blank", { bitpontEthereumUsdcFeeNotice: "   " }],
  ["redirect information is hidden", { bitpontEthereumUsdcFeeNotice: notice, redirectionInfo: "hidden" }],
] as const) {
  test(`hides USDC funding when ${condition}`, async ({ checkout, credentials, sdk, hermetic }) => {
    test.skip(!hermetic.enabled, CRYPTOPAY_NO_REDIRECT);
    await checkout.open({
      body: paymentBody({ profile_id: credentials.profileId(connectorEnum.CRYPTOPAY) }),
      options,
    });
    await sdk.selectPaymentMethodOrSkip("Crypto");
    await expect(sdk.paymentElement.getByText(/Bitpont/)).toHaveCount(0);
  });
}

test("optional Ethereum USDC funding keeps the Cryptopay invoice flow intact", async ({
  checkout,
  credentials,
  sdk,
  page,
  hermetic,
}) => {
  test.skip(!hermetic.enabled, CRYPTOPAY_NO_REDIRECT);
  const visits: string[] = [];
  await page.context().route("https://www.bitpont.com/**", async (route) => {
    visits.push(route.request().url());
    await route.fulfill({ contentType: "text/plain", body: "External funding review" });
  });
  await checkout.open({
    body: paymentBody({ profile_id: credentials.profileId(connectorEnum.CRYPTOPAY) }),
    options: { bitpontEthereumUsdcFeeNotice: notice },
  });
  await sdk.selectPaymentMethodOrSkip("Crypto");

  const panel = sdk.paymentElement.locator("details").filter({ hasText: "Bitpont" });
  const summary = panel.locator("summary");
  await expect(summary).toHaveText(`Bitpont · ${notice}`);
  await expect(panel.locator("a").first()).toBeHidden();
  await summary.click();
  const links = panel.getByRole("link");
  await expect(links).toHaveCount(4);
  const urls = [
    "https://www.bitpont.com/swap/ethereum/eth/usdc/",
    "https://www.bitpont.com/bridge/base/usdc/ethereum/usdc/",
    "https://www.bitpont.com/bridge/arbitrum/usdc/ethereum/usdc/",
    "https://www.bitpont.com/bridge/evm-56/usdc/ethereum/usdc/",
  ];
  expect(visits).toEqual([]);
  for (const [index, url] of urls.entries()) {
    const link = links.nth(index);
    await expect(link).toHaveAttribute("href", url);
    await expect(link).toHaveAttribute("target", "_blank");
    await expect(link).toHaveAttribute("rel", "noopener noreferrer");
    const [external] = await Promise.all([page.context().waitForEvent("page"), link.click()]);
    await expect(external).toHaveURL(url);
    expect(await external.evaluate(() => document.referrer)).toBe("");
    await external.close();
  }
  expect(visits).toEqual(urls);

  const confirm = await payAndCaptureConfirm(page, sdk, hermetic);
  expectConfirmRequest(confirm, {
    payment_method: "crypto",
    payment_method_type: "crypto_currency",
    payment_method_data: { crypto: {} },
  });
  expect(confirm.request.payment_experience).toBe("redirect_to_url");
  await expectRedirectedTo(
    page,
    hermetic,
    /hosted-business-sandbox\.cryptopay\.me\/invoices/,
    confirm,
  );
});
