// SEPA direct debit via Stripe (bank_debit / sepa).
//
// There is no provider page: the SDK collects the IBAN, confirms, and goes to
// return_url itself with the status the router answered.
//
// Stripe takes a new IBAN only with proof that the shopper accepted the SEPA mandate.
// The SDK shows the mandate text on every SEPA payment but sends the acceptance only
// when the payment was created with mandate_data, so the payment body has one. Without
// it Stripe answers "This PaymentIntent requires a mandate" and the payment fails.
//
// Hermetic-capable: recordings/03-bank-transfers/05-stripe-sepa-debit.json.
//
// Live: setup/merchant-setup.js enables it on the Stripe MCA; the Stripe test
// account must have it enabled too. Skipped on a merchant provisioned without it.
import {
  test,
  expect,
  paymentBody,
  defaultBillingAddress,
  connectorEnum,
  expectConfirmRequest,
  expectReturnedWith,
  expectShopShowsFailure,
  payAndCaptureConfirm,
  type Hermetic,
  type Sdk,
} from "../../fixtures";
import type { Page } from "@playwright/test";

// Stripe's test IBAN for a debit that succeeds.
const IBAN = "DE89370400440532013000";

async function payWithSepaDebit(page: Page, sdk: Sdk, hermetic: Hermetic) {
  await sdk.selectPaymentMethodOrSkip("SEPA Debit");
  // The mandate text a SEPA debit must show before the shopper confirms.
  await expect(
    sdk.text(/you authorise .* to debit your account/),
  ).toBeVisible();
  await sdk.safeType("iban", IBAN);

  const confirm = await payAndCaptureConfirm(page, sdk, hermetic);
  expectConfirmRequest(confirm, {
    payment_method: "bank_debit",
    payment_method_type: "sepa",
    payment_method_data: { bank_debit: { sepa_bank_debit: { iban: IBAN } } },
  });
  // Dropping either of these makes Stripe refuse the debit (see the top of the file).
  const acceptance = { acceptance_type: "online" };
  expect(confirm.request).toMatchObject({
    customer_acceptance: acceptance,
    mandate_data: { customer_acceptance: acceptance },
  });
  expect(confirm.status).toBe(200);
}

test.describe("Stripe SEPA direct debit payment flow", () => {
  test.beforeEach(async ({ checkout, credentials }) => {
    const address = {
      ...defaultBillingAddress,
      country: "DE",
      state: "Berlin",
    };
    const base = paymentBody();
    await checkout.open({
      body: paymentBody({
        profile_id: credentials.profileId(connectorEnum.STRIPE),
        // New for every payment: with a saved debit the checkout would open on the
        // saved-methods screen, where a live run would skip SEPA as "not offered".
        customer_id: `stripe_sepa_debit_${Date.now()}`,
        currency: "EUR",
        setup_future_usage: "off_session",
        mandate_data: {
          mandate_type: { multi_use: { amount: 2999, currency: "EUR" } },
        },
        billing: { ...base.billing, address },
        shipping: { ...base.shipping, address },
      }),
    });
  });

  test("should submit the SEPA debit and return with it processing", async ({
    page,
    sdk,
    hermetic,
    checkout,
  }) => {
    await payWithSepaDebit(page, sdk, hermetic);
    // Accepted, not yet settled: the bank takes days, so the payment stays `processing`.
    await expectReturnedWith(page, "processing", {
      paymentId: checkout.lastIntent!.paymentId,
    });
  });

  // Hermetic only: Stripe's failing test IBANs fail after the confirm, once the
  // debit is processing; a debit refused at confirm can't be had on demand.
  test(
    "should return with a failed payment when the SEPA debit is refused",
    { tag: "@hermetic-only" },
    async ({ page, sdk, hermetic, checkout, api }) => {
      hermetic.override("confirm", {
        status: "failed",
        error_code: "debit_not_authorized",
        error_message: "The debit was not authorized.",
      });
      await payWithSepaDebit(page, sdk, hermetic);
      await expectReturnedWith(page, "failed", {
        paymentId: checkout.lastIntent!.paymentId,
      });
      await expectShopShowsFailure(page, checkout, api);
    },
  );
});
