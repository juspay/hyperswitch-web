import type { Page } from "@playwright/test";
import {
  test,
  expect,
  paymentBody,
  stripeCards,
  type Checkout,
} from "../../fixtures";
import {
  CARD_FORM_FIELDS as FIELDS,
  cardFormFieldInput as fieldInput,
  type CardFormField as Field,
  type HyperMethodWithCardForm,
} from "./card-form-helpers";

declare global {
  interface Window {
    cardFormEvents: string[];
    destroyCardFormField: (field: string) => void;
  }
}

const body = paymentBody({
  customer_id: "card_form_focus_events_user",
  authentication_type: "no_three_ds",
});
const card = stripeCards.successCard;
const CARD_NUMBER_VALID_ONLY_AT_16_DIGITS = "4111111111111111";
const OUTSIDE = "#outside-card-form";
const TYPING_DELAY_MS = 30;
const FOCUS_SETTLE_MS = 500;

const events = (page: Page) => page.evaluate(() => window.cardFormEvents);

const waitForEvent = (page: Page, event: string) =>
  expect.poll(() => events(page)).toContain(event);

async function mountCardForm(
  page: Page,
  clientSecret: string,
  fields: readonly Field[] = FIELDS,
): Promise<void> {
  await page.evaluate(
    ({ clientSecret, fields, outside }) => {
      const hyper = (
        window as unknown as { HyperMethod: HyperMethodWithCardForm }
      ).HyperMethod;
      window.cardFormEvents = [];
      const destroyers: Record<string, () => void> = {};
      window.destroyCardFormField = (field) => destroyers[field]();
      const log = (event: string) => window.cardFormEvents.push(event);
      const form = hyper.elements({ clientSecret }).createCardForm();
      form.on("change", (event) => {
        if (event.eventName !== "cardDetailsChange") return;
        const card = event.payload as Record<string, boolean>;
        log(
          `form number:${card.isCardNumberComplete} expiry:${card.isExpiryComplete} cvc:${card.isCvcComplete}`,
        );
      });

      const container = document.createElement("div");
      container.style.cssText =
        "position:fixed;top:0;left:0;width:360px;z-index:2147483647;background:#fff";
      document.body.appendChild(container);
      const outsideInput = document.createElement("input");
      outsideInput.id = outside.slice(1);
      container.appendChild(outsideInput);

      for (const field of fields) {
        const mount = document.createElement("div");
        mount.id = `card-form-${field}`;
        container.appendChild(mount);
        const handle = form.create(field, {
          subscriptionEvents: ["cardDetailsChange"],
        });
        handle.on("change", (state) =>
          log(
            `${field} change ${state.complete ? "complete" : "incomplete"} ${state.valid ? "valid" : "invalid"}`,
          ),
        );
        handle.on("focus", () => log(`${field} focus`));
        handle.on("blur", () => log(`${field} blur`));
        handle.mount(`#card-form-${field}`);
        destroyers[field] = () => handle.destroy();
      }
    },
    { clientSecret, fields: [...fields], outside: OUTSIDE },
  );
  for (const field of fields) {
    await expect(fieldInput(page, field)).toBeVisible();
  }
}

async function typeCard(page: Page): Promise<void> {
  const delay = TYPING_DELAY_MS;
  await fieldInput(page, "cardNumber").pressSequentially(
    CARD_NUMBER_VALID_ONLY_AT_16_DIGITS,
    {
      delay,
    },
  );
  await waitForEvent(page, "cardExpiry focus");
  await fieldInput(page, "cardExpiry").pressSequentially(
    card.card_exp_month + card.card_exp_year,
    { delay },
  );
  await waitForEvent(page, "cardCvc focus");
  await fieldInput(page, "cardCvc").pressSequentially(card.cvc, { delay });
  await waitForEvent(page, "cardCvc blur");
  await waitForEvent(page, "form number:true expiry:true cvc:true");
}

function expectCompleteBeforeBlur(
  log: string[],
  field: Field,
  formSaysComplete: RegExp,
): void {
  expect(log, `${field} blur in ${JSON.stringify(log)}`).toContain(
    `${field} blur`,
  );
  const beforeBlur = log.slice(0, log.indexOf(`${field} blur`));
  expect(beforeBlur, `${field}'s own change event before its blur`).toContain(
    `${field} change complete valid`,
  );
  expect(
    beforeBlur.some((event) => formSaysComplete.test(event)),
    `cardDetailsChange with ${field} complete before its blur, in ${JSON.stringify(log)}`,
  ).toBe(true);
}

async function openCompleteCardForm(
  page: Page,
  checkout: Checkout,
): Promise<void> {
  const { clientSecret } = await checkout.open({ body, waitForReady: true });
  await mountCardForm(page, clientSecret);
  await typeCard(page);
  await page.evaluate(() => {
    window.cardFormEvents = [];
  });
}

test.describe("Card form focus and blur events @hermetic-only", () => {
  test("a completed field reports itself complete before it reports blur", async ({
    checkout,
    page,
  }) => {
    const { clientSecret } = await checkout.open({ body, waitForReady: true });
    await mountCardForm(page, clientSecret);
    await typeCard(page);

    const log = await events(page);
    const formSaysComplete: Record<Field, RegExp> = {
      cardNumber: /^form number:true/,
      cardExpiry: /^form number:true expiry:true/,
      cardCvc: /^form number:true expiry:true cvc:true$/,
    };
    for (const field of FIELDS) {
      expectCompleteBeforeBlur(log, field, formSaysComplete[field]);
    }
  });

  test("a completed card number with no expiry field reports itself complete, then blurs", async ({
    checkout,
    page,
  }) => {
    const { clientSecret } = await checkout.open({ body, waitForReady: true });
    await mountCardForm(page, clientSecret, ["cardNumber", "cardCvc"]);
    await fieldInput(page, "cardNumber").pressSequentially(
      CARD_NUMBER_VALID_ONLY_AT_16_DIGITS,
      { delay: TYPING_DELAY_MS },
    );
    await waitForEvent(page, "cardNumber blur");
    await page.waitForTimeout(FOCUS_SETTLE_MS);

    const log = await events(page);
    expectCompleteBeforeBlur(log, "cardNumber", /^form number:true/);
    expect(log).not.toContain("cardCvc focus");
  });

  test("a completed card number blurs after the expiry field was destroyed", async ({
    checkout,
    page,
  }) => {
    const { clientSecret } = await checkout.open({ body, waitForReady: true });
    await mountCardForm(page, clientSecret);
    await fieldInput(page, "cardNumber").pressSequentially("4", {
      delay: TYPING_DELAY_MS,
    });
    await page.evaluate(() => window.destroyCardFormField("cardExpiry"));
    await expect(fieldInput(page, "cardExpiry")).toHaveCount(0);
    await fieldInput(page, "cardNumber").pressSequentially(
      CARD_NUMBER_VALID_ONLY_AT_16_DIGITS.slice(1),
      { delay: TYPING_DELAY_MS },
    );
    await waitForEvent(page, "cardNumber blur");
    await page.waitForTimeout(FOCUS_SETTLE_MS);

    const log = await events(page);
    expectCompleteBeforeBlur(log, "cardNumber", /^form number:true/);
    expect(log).not.toContain("cardCvc focus");
  });

  test("revisiting a completed field without editing it changes nothing", async ({
    checkout,
    page,
  }) => {
    await openCompleteCardForm(page, checkout);

    for (const field of FIELDS) {
      await fieldInput(page, field).click();
      await waitForEvent(page, `${field} focus`);
      await page.locator(OUTSIDE).click();
      await waitForEvent(page, `${field} blur`);
      await page.waitForTimeout(FOCUS_SETTLE_MS);
    }

    expect(await events(page)).toEqual([
      "cardNumber focus",
      "cardNumber blur",
      "cardExpiry focus",
      "cardExpiry blur",
      "cardCvc focus",
      "cardCvc blur",
    ]);
  });

  test("leaving a completed expiry for the card number keeps focus there", async ({
    checkout,
    page,
  }) => {
    await openCompleteCardForm(page, checkout);

    await fieldInput(page, "cardExpiry").click();
    await waitForEvent(page, "cardExpiry focus");
    await fieldInput(page, "cardNumber").click();
    await waitForEvent(page, "cardNumber focus");
    await page.waitForTimeout(FOCUS_SETTLE_MS);

    expect(await events(page)).toEqual([
      "cardExpiry focus",
      "cardExpiry blur",
      "cardNumber focus",
    ]);
  });
});
