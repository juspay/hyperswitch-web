// Card payment on the Trustpay profile: a successful no-3DS payment, a 3DS
// payment that starts the challenge, and an invalid card number.
//
// Hermetic-capable. The spec fixture (recordings/02-cards/05-card-trustpay.json)
// answers confirm on the Trustpay profile: no_three_ds -> succeeded, three_ds ->
// requires_customer_action + next_action.redirect_to_url. Live gets the real
// router and Trustpay.
import {
  test,
  expect,
  paymentBody,
  trustpayCards,
  connectorEnum,
  expectConfirmedWith,
  expectRedirectedToNextAction,
  payAndCaptureConfirm,
  RETURN_ORIGIN,
  typeCard,
  type TestCredentials,
} from "../../fixtures";
import { HYPERSWITCH_API_URL } from "../../fixtures/env";

// Each test creates its own intent on the Trustpay profile with the given authentication type.
const body = (
  credentials: TestCredentials,
  authentication_type: "no_three_ds" | "three_ds",
) =>
  paymentBody({
    profile_id: credentials.profileId(connectorEnum.TRUSTPAY),
    authentication_type,
    customer_id: "new_customer_id",
  });

test.describe("Trustpay Card Payment flow test", () => {
  test("should complete the card payment successfully (No 3DS)", async ({
    checkout,
    credentials,
    sdk,
    page,
    hermetic,
  }) => {
    await checkout.open({ body: body(credentials, "no_three_ds") });

    await typeCard(sdk, trustpayCards.successCard);
    await sdk.submit();

    await expect(page.getByText("Thanks for your order!")).toBeVisible({
      timeout: 30_000,
    });
    await expectConfirmedWith(hermetic, trustpayCards.successCard.cardNo);
  });

  test("should show the 3DS challenge page", async ({
    checkout,
    credentials,
    sdk,
    page,
    hermetic,
  }) => {
    const shop = await checkout.open({
      body: body(credentials, "three_ds"),
    });

    await typeCard(sdk, trustpayCards.threeDSCard);
    const confirm = await payAndCaptureConfirm(page, sdk, hermetic);

    // The router can answer 200 for a payment that never reached the challenge
    // (e.g. `processing` after a Trustpay 502), so check the answer itself.
    expect(confirm.status).toBe(200);
    expect(confirm.body).toMatchObject({
      status: "requires_customer_action",
      next_action: {
        type: "redirect_to_url",
        redirect_to_url: expect.any(String),
      },
    });
    await expectRedirectedToNextAction(hermetic);

    if (!hermetic.enabled) {
      // Live only: the router's redirect page forwards to the 3DS provider. The
      // shopper must end up there, not on the shop, the router or return_url.
      const ours = [
        new URL(shop.url).origin,
        new URL(HYPERSWITCH_API_URL).origin,
        RETURN_ORIGIN,
      ];
      await page.waitForURL(
        (url) => url.protocol === "https:" && !ours.includes(url.origin),
        { timeout: 30_000, waitUntil: "commit" },
      );
    }
  });

  test("should fail with an invalid card number", async ({
    checkout,
    credentials,
    sdk,
    page,
  }) => {
    await checkout.open({ body: body(credentials, "no_three_ds") });

    await typeCard(sdk, trustpayCards.invalidCard);
    await sdk.submit();

    await expect(page.getByText("Please enter valid details")).toBeVisible({
      timeout: 10_000,
    });
  });
});
