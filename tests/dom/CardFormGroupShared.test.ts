import { describe, expect, it, vi } from "vitest";
import * as Shared from "../../src/hyper-loader/CardFormGroupShared.bs.js";
import * as Mount from "../../src/hyper-loader/CoordinatorMount.bs.js";
import { posted } from "../helpers/lifecycle-fixtures";
// Generated channel defaults omit the mount record assigned by the broker.
const makeChannel = (...args: Parameters<typeof Shared.makeCoordinatorChannel>) =>
  Shared.makeCoordinatorChannel(...args) as Omit<ReturnType<typeof Shared.makeCoordinatorChannel>, "mountRef"> & { mountRef: { contents: { iframe: HTMLIFrameElement } | undefined } };
const iframe = () => document.body.appendChild(document.createElement("iframe"));
describe("CardFormGroupShared channel lifecycle", () => {
  it("requires the exact source window and origin and tolerates absent frames", () => {
    const frame = iframe();
    const source = frame.contentWindow;
    expect(Shared.isFromIframe({
      source,
      origin: "https://sdk.test"
    }, frame, "https://sdk.test")).toBe(true);
    expect(Shared.isFromIframe({
      source: window,
      origin: "https://sdk.test"
    }, frame, "https://sdk.test")).toBe(false);
    expect(Shared.isFromIframe({
      source,
      origin: "https://attacker.test"
    }, frame, "https://sdk.test")).toBe(false);
    expect(Shared.isFromIframe({
      source,
      origin: "https://sdk.test"
    }, undefined, "https://sdk.test")).toBe(false);
    expect(Shared.eventDataJson({
      data: {
        harmless: true
      }
    })).toEqual({
      harmless: true
    });
    expect(Shared.eventDataJson({
      get data() {
        throw new Error("unreadable");
      }
    })).toBeNull();
  });
  it("queues commands until mount and readiness, then flushes in order exactly once", () => {
    const channel = makeChannel("group", "https://sdk.test");
    Shared.postCoordinatorCommand(channel, [["command", "first"]]);
    Shared.flushPendingCoordinatorCommands(channel);
    channel.mountRef.contents = {
      iframe: iframe()
    };
    const spy = vi.spyOn(channel.mountRef.contents!.iframe.contentWindow!, "postMessage");
    Shared.postCoordinatorCommand(channel, [["command", "second"]]);
    Shared.flushPendingCoordinatorCommands(channel);
    expect(spy).not.toHaveBeenCalled();
    channel.readyRef.contents = true;
    Shared.flushPendingCoordinatorCommands(channel);
    Shared.flushPendingCoordinatorCommands(channel);
    Shared.postCoordinatorCommand(channel, [["command", "third"]]);
    expect(posted(spy)).toEqual([{
      command: "first"
    }, {
      command: "second"
    }, {
      command: "third"
    }]);
    expect(channel.pendingCommandsRef.contents).toEqual([]);
    spy.mockImplementation(() => {
      throw new Error("closed frame");
    });
    expect(() => Shared.postCoordinatorCommand(channel, [["command", "fails"]])).not.toThrow();
    expect(() => Shared.postToCoordinator({
      get iframe() {
        throw new Error("removed");
      }
    }, [])).not.toThrow();
  });
  it("sends field mount options to the configured SDK origin without transferring a port", () => {
    const channel = makeChannel("group", "https://sdk.test");
    const field = iframe();
    const post = vi.spyOn(field.contentWindow!, "postMessage");
    const config = { paymentElementCreate: true, iframeId: "card-number" };
    Shared.postFieldMountConfig(channel, field, config);
    expect(post).toHaveBeenCalledExactlyOnceWith(JSON.stringify(config), channel.origin);
  });
  it("removes the coordinator iframe and its fullscreen slot on repeated teardown", () => {
    const mount = Mount.create(document.body, "lifecycle", "cardFormCoordinator", "vault", "group", "https://sdk.test");
    expect(mount.iframe.isConnected).toBe(true);
    expect(mount.fullscreenSlot.isConnected).toBe(true);
    Mount.teardown(mount);
    Mount.teardown(mount);
    expect(mount.container.isConnected).toBe(false);
    expect(mount.iframe.isConnected).toBe(false);
    expect(mount.fullscreenSlot.isConnected).toBe(false);
  });
  it("merges valid subscriptions once and chooses nonempty field appearance", () => {
    const subscriptions = {
      contents: ["ready"]
    };
    expect(Shared.mergeSubscriptionEvents(subscriptions, {
      subscriptionEvents: ["change", false, "ready", "change"]
    })).toBe(true);
    expect(subscriptions.contents).toEqual(["ready", "change"]);
    for (const value of [{}, {
      subscriptionEvents: [false, "ready"]
    }, {
      subscriptionEvents: "change"
    }]) {
      expect(Shared.mergeSubscriptionEvents(subscriptions, value)).toBe(false);
    }
    const group = {
      theme: "night"
    };
    for (const appearance of [undefined, null, {}, false, []]) {
      expect(Shared.resolveFieldAppearance({
        appearance
      }, group)).toBe(group);
    }
    expect(Shared.resolveFieldAppearance({
      appearance: {
        theme: "stripe"
      }
    }, group)).toEqual({
      theme: "stripe"
    });
    const options = {
      placeholder: "Synthetic"
    };
    expect(Shared.optionsWithAppearance(options, group)).toEqual({
      ...options,
      appearance: group
    });
    expect(options).not.toHaveProperty("appearance");
  });
  it("builds the field mount envelope and forwards only documented updates", () => {
    const appearance = {
      theme: "night"
    };
    const paymentOptions = Shared.buildPaymentOptions(appearance, "en", [["clientSecret", "pi_unit_secret_test"]]);
    expect(paymentOptions).toEqual({
      appearance,
      locale: "en",
      fonts: [],
      clientSecret: "pi_unit_secret_test"
    });
    const config = Shared.buildFieldMountConfig(paymentOptions, {}, "field", "pk_test_unit", [["endpoint", "https://api.sdk.test"]], "sdk_unit", "unit", "Visa", undefined);
    expect(config).toMatchObject({
      iframeId: "field",
      endpoint: "https://api.sdk.test",
      paymentOptions,
      sdkSessionId: "sdk_unit",
      savedCardBrand: "Visa",
      cardCollectionMode: "tokenise",
      blockConfirm: false,
      redirectionFlags: {
        shouldUseTopRedirection: false,
        shouldRemoveBeforeUnloadEvents: false
      }
    });
    const frame = iframe();
    const post = vi.spyOn(frame.contentWindow!, "postMessage");
    const options = {
      savedCard: {
        paymentToken: "tok_test",
        paymentMethodData: {
          card: {
            cardNetwork: "Visa"
          }
        }
      }
    };
    expect(Shared.postFieldUpdate({
      contents: frame
    }, options)).toEqual(options.savedCard);
    expect(posted(post)).toEqual([{
      paymentElementsUpdate: true,
      options
    }, {
      savedCardBrand: "Visa"
    }]);
    Shared.postFieldUpdate({
      contents: frame
    }, {});
    expect(posted(post).at(-1)).toEqual({
      paymentElementsUpdate: true,
      options: {}
    });
    const fields = {
      contents: {}
    };
    Shared.registerField(fields, "field", "cardCvc", [["test", true]]);
    expect(fields.contents).toEqual({
      field: {
        id: "field",
        type: "cardCvc",
        test: true
      }
    });
    expect(Shared.uniqueId("unit")).toMatch(/^unit-\d+-\d+/);
  });
});
