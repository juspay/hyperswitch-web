// Adyen AlipayHK (wallet / ali_pay_hk, redirect_to_url).
//
// Hermetic-capable: the SDK half (AlipayHK offered, confirm body, navigation
// to next_action.redirect_to_url) runs against
// recordings/04-alternative-payments/06-adyen-alipayhk.json, which redirects to
// a stubbed checkoutshopper-test.adyen.com page.
import {
  test,
  expect,
  paymentBody,
  defaultBillingAddress,
  connectorEnum,
  FULLSCREEN_IFRAME,
  PAYMENT_ELEMENT_IFRAME,
  cancelOnProviderPage,
  expectConfirmRequest,
  expectRedirectedTo,
  payAndCaptureConfirm,
} from "../../fixtures";

test.describe("Adyen AlipayHK payment flow", () => {
  test.beforeEach(async ({ checkout, credentials }) => {
    const adyenProfileId = credentials.profileId(connectorEnum.ADYEN);
    expect(
      adyenProfileId,
      "Adyen connector credentials are missing — add adyen to creds.json to run this test.",
    ).toBeTruthy();

    const base = paymentBody();
    await checkout.open({
      body: paymentBody({
        profile_id: adyenProfileId,
        currency: "HKD",
        billing: {
          ...base.billing,
          address: { ...defaultBillingAddress, country: "HK" },
        },
        shipping: {
          ...base.shipping,
          address: { ...defaultBillingAddress, country: "HK" },
        },
      }),
    });
  });

  // NOTE: The Adyen Acquirer Simulator page (authorised / cancelled / error /
  // refused buttons) is intermittent, so the test intentionally stops at the
  // redirect — it asserts the browser reaches the Adyen-hosted page and does
  // not interact with the simulator outcomes.
  test("should redirect to Adyen for the AlipayHK payment", async ({
    page,
    sdk,
    hermetic,
  }) => {
    await expect(page.locator(PAYMENT_ELEMENT_IFRAME)).toBeVisible();

    await sdk.selectPaymentMethodOrSkip("AlipayHK");

    const confirm = await payAndCaptureConfirm(page, sdk, hermetic);
    expectConfirmRequest(confirm, {
      payment_method: "wallet",
      payment_method_type: "ali_pay_hk",
      payment_method_data: { wallet: { ali_pay_hk_redirect: {} } },
    });

    await expectRedirectedTo(page, hermetic, /adyen/, confirm);
  });

  // Hermetic only: the real page can't be cancelled reliably from a test
  // (Adyen's simulator is intermittent, see above). The stub's cancel link
  // takes the route the router gives a cancelled payment.
  test(
    "should return the shopper with a failed payment when AlipayHK is cancelled",
    { tag: "@hermetic-only" },
    async ({ page, sdk, hermetic, checkout, api }) => {
      await sdk.selectPaymentMethodOrSkip("AlipayHK");
      const confirm = await payAndCaptureConfirm(page, sdk, hermetic);
      expectConfirmRequest(confirm, {
        payment_method: "wallet",
        payment_method_type: "ali_pay_hk",
      });
      await expectRedirectedTo(page, hermetic, /adyen\.com/, confirm);
      await cancelOnProviderPage(page, checkout, api);
    },
  );

  // QR variant. The router has no AlipayHK QR payment method data (WalletData has
  // only ali_pay_hk_redirect), so, as with DuitNow, the shopper confirms the
  // ordinary way and the connector answers with next_action qr_code_information.
  //
  // Hermetic only: Adyen, the only AlipayHK connector the test merchant has,
  // answers with a redirect, and nobody can scan a real code from a test.
  test.describe("QR code", { tag: "@hermetic-only" }, () => {
    const QR_IMAGE =
      "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==";

    test.beforeEach(async ({ page, sdk, hermetic }) => {
      hermetic.override("confirm", {
        next_action: {
          type: "qr_code_information",
          image_data_url: QR_IMAGE,
          redirect_to_url: undefined,
        },
      });

      await sdk.selectPaymentMethodOrSkip("AlipayHK");
      const confirm = await payAndCaptureConfirm(page, sdk, hermetic);
      expectConfirmRequest(confirm, {
        payment_method: "wallet",
        payment_method_type: "ali_pay_hk",
        payment_method_data: { wallet: { ali_pay_hk_redirect: {} } },
      });

      await expect(
        page.frameLocator(FULLSCREEN_IFRAME).locator("img").first(),
      ).toHaveAttribute("src", QR_IMAGE, { timeout: 30_000 });
      // Unpaid: the SDK has polled the payment at least once and keeps the code up.
      await hermetic.waitForCall("retrieve");
      await expect(page.locator(FULLSCREEN_IFRAME)).toBeVisible();
      await expect(sdk.submitButton).toBeDisabled();
    });

    test("should complete the payment once the AlipayHK QR code is paid", async ({
      page,
      hermetic,
    }) => {
      hermetic.setIntent({ status: "succeeded" });
      await expect(page.getByText("Thanks for your order!")).toBeVisible({
        timeout: 15_000,
      });
      await expect(page.locator(FULLSCREEN_IFRAME)).toHaveCount(0);
    });

    test("should report the failure when the AlipayHK QR payment fails", async ({
      page,
      sdk,
      hermetic,
    }) => {
      hermetic.setIntent({ status: "failed" });
      await expect(page.locator("#payment-message")).toHaveText(
        "Payment failed. Please check your payment method.",
        { timeout: 15_000 },
      );
      await expect(page.locator(FULLSCREEN_IFRAME)).toHaveCount(0);
      await expect(sdk.submitButton).toBeEnabled();
    });
  });
});
