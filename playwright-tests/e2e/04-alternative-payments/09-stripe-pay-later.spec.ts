// Affirm and Afterpay / Clearpay via Stripe (pay_later, redirect_to_url).
//
// Hermetic-capable: confirm body, the redirect to Stripe, and coming back paid
// or failed run against recordings/04-alternative-payments/09-stripe-pay-later.json,
// whose stand-in for Stripe's test-mode page has the same two links as the real one.
//
// Live: setup/merchant-setup.js enables both on the Stripe MCA; the Stripe test
// account must have them enabled too. Skipped on a merchant provisioned without them.
import {
  test,
  expect,
  paymentBody,
  connectorEnum,
  cancelOnProviderPage,
  expectConfirmRequest,
  expectRedirectedTo,
  expectReturnedWith,
  payAndCaptureConfirm,
} from "../../fixtures";

const METHODS = [
  {
    name: "Affirm",
    label: "Affirm",
    type: "affirm",
    data: { affirm_redirect: {} },
    customer: "stripe_affirm_user",
  },
  {
    name: "Afterpay / Clearpay",
    label: "After Pay",
    type: "afterpay_clearpay",
    data: { afterpay_clearpay_redirect: {} },
    customer: "stripe_afterpay_user",
  },
];

for (const { name, label, type, data, customer } of METHODS) {
  test.describe(`${name} redirect payment flow`, () => {
    test.beforeEach(async ({ page, sdk, hermetic, checkout, credentials }) => {
      await checkout.open({
        body: paymentBody({
          profile_id: credentials.profileId(connectorEnum.STRIPE),
          customer_id: customer,
          // Pay-later providers set a minimum amount; the default USD 29.99 may be under it.
          amount: 10_000,
          order_details: [
            { product_name: "Apple iPhone 15", quantity: 1, amount: 10_000 },
          ],
        }),
      });

      await sdk.selectPaymentMethodOrSkip(label);
      // The method's form loads lazily, and Pay is ignored until it has mounted: the
      // button then stays on "Processing..." and no confirm is sent. This text is in it.
      await expect(sdk.text("After submitting your order").first()).toBeVisible(
        {
          timeout: 15_000,
        },
      );
      const confirm = await payAndCaptureConfirm(page, sdk, hermetic);
      expectConfirmRequest(confirm, {
        payment_method: "pay_later",
        payment_method_type: type,
        payment_method_data: { pay_later: data },
      });
      expect(confirm.status).toBe(200);
      await expectRedirectedTo(page, hermetic, /stripe\.com/, confirm);
    });

    test(`should complete the ${name} payment`, async ({
      page,
      checkout,
      api,
    }) => {
      const { paymentId } = checkout.lastIntent!;
      await page.getByText(/authorize test payment/i).click();
      await expectReturnedWith(page, "succeeded", { paymentId });
      await api.pollPaymentStatus(paymentId, "succeeded");
    });

    test(`should return the shopper with a failed payment when ${name} is declined`, async ({
      page,
      checkout,
      api,
    }) => {
      await cancelOnProviderPage(page, checkout, api, /fail test payment/i);
    });
  });
}
