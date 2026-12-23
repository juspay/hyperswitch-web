import type { Page } from "@playwright/test";

export const CARD_FORM_FIELDS = [
  "cardNumber",
  "cardExpiry",
  "cardCvc",
] as const;
export type CardFormField = (typeof CARD_FORM_FIELDS)[number];

const CARD_FORM_INPUTS: Record<CardFormField, string> = {
  cardNumber: "#card-number",
  cardExpiry: "#card-expiry",
  cardCvc: "#card-cvc",
};

export const cardFormFieldInput = (page: Page, field: CardFormField) =>
  page
    .frameLocator(`#orca-payment-element-iframeRef-card-form-${field}`)
    .locator(CARD_FORM_INPUTS[field]);

export type CardFormListener = (payload: Record<string, unknown>) => void;

export interface CardFormUnderTest {
  confirmPayment(): Promise<Record<string, unknown>>;
  on(event: string, cb: CardFormListener): void;
  create(
    type: string,
    options: Record<string, unknown>,
  ): {
    mount(selector: string): void;
    destroy(): void;
    on(event: string, cb: CardFormListener): void;
  };
}

export interface HyperMethodWithCardForm {
  elements(options: { clientSecret: string }): {
    createCardForm(): CardFormUnderTest;
  };
}
