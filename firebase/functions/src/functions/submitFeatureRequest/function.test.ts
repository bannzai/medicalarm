// submitFeatureRequest のユニットテスト。fetch と Slack のエラー通知をモックしてハンドラを直接実行し、
// Slack の chat.postMessage へ送る本文の形式を確かめる。

import type { OnCallResponse } from "../../core/response";

/** onCall のモックが返す、テストから直接呼ぶハンドラ。 */
type Handler = (req: {
  auth?: { uid?: string | null } | null;
  data?: Record<string, unknown>;
}) => Promise<OnCallResponse>;

jest.mock("firebase-functions/v2/https", () => ({
  onCall: (_opts: unknown, handler: unknown) => handler,
}));

jest.mock("firebase-functions", () => ({
  logger: { info: jest.fn(), error: jest.fn(), warn: jest.fn() },
}));

jest.mock("firebase-functions/params", () => ({
  defineSecret: () => ({ value: () => "test-bot-token" }),
}));

const mockFetch = jest.fn();
global.fetch = mockFetch;

/** Slack Web API の応答を作る。Slack は失敗も HTTP 200 で返し、本文の ok と error で知らせる */
function slackResponse(body: { ok: boolean; error?: string; channel?: { is_private?: boolean } }, status = 200) {
  return { ok: status >= 200 && status < 300, status, json: async () => body };
}

/** 投稿先が非公開チャンネルの時の conversations.info の応答。投稿の前の確かめを通すテストの既定 */
const privateChannelInfo = slackResponse({ ok: true, channel: { is_private: true } });

/**
 * fetch のモックに、conversations.info へは [conversationsInfo] を、chat.postMessage へは [postMessage] を返させる。
 * Error を渡すと、その呼び出しを Error で失敗させる (通信の失敗)。
 */
function mockSlack({
  postMessage,
  conversationsInfo,
}: {
  postMessage: unknown;
  conversationsInfo: unknown;
}) {
  mockFetch.mockImplementation(async (url: string) => {
    const response = url.startsWith("https://slack.com/api/conversations.info") ? conversationsInfo : postMessage;
    if (response instanceof Error) throw response;
    return response;
  });
}

/** fetch で送った chat.postMessage の本文 */
function postedBody(): { channel: string; text: string } {
  return JSON.parse(mockFetch.mock.calls.find(([url]) => url === "https://slack.com/api/chat.postMessage")?.[1].body);
}

/** chat.postMessage が呼ばれた回数 */
function postMessageCallCount(): number {
  return mockFetch.mock.calls.filter(([url]) => url === "https://slack.com/api/chat.postMessage").length;
}

const mockReport = jest.fn();
jest.mock("../../core/slack", () => ({ report: mockReport }));

// eslint-disable-next-line @typescript-eslint/no-var-requires
const handler = require("./function") as Handler;

describe("submitFeatureRequest", () => {
  beforeEach(() => {
    mockFetch.mockReset();
    mockReport.mockReset();
    jest.requireMock("firebase-functions").logger.error.mockClear();
  });

  it("全項目を指定した時、Slack に区切り線で囲んだ内容と付帯情報を送る", async () => {
    mockSlack({ postMessage: slackResponse({ ok: true }), conversationsInfo: privateChannelInfo });

    const response = await handler({
      auth: { uid: "user-1" },
      data: { content: "通知音を選びたい", emailAddress: "test@example.com", appVersion: "1.2.3", platform: "iOS" },
    });

    expect(response).toEqual({ result: "OK", statusCode: 200, data: { ok: true } });
    expect(mockFetch).toHaveBeenCalledWith(
      "https://slack.com/api/chat.postMessage",
      expect.objectContaining({
        method: "POST",
        headers: expect.objectContaining({ authorization: "Bearer test-bot-token" }),
      })
    );
    expect(postedBody()).toEqual({
      channel: "C0C0LRV6CHX",
      text: [
        "💡 新規機能要望",
        "",
        "[UserID] user-1",
        "[Email] test@example.com",
        "[AppVersion] 1.2.3",
        "[Platform] iOS",
        "━━━━━━━━━━━━━━━━━━━━",
        "内容:",
        "通知音を選びたい",
        "━━━━━━━━━━━━━━━━━━━━",
      ].join("\n"),
    });
  });

  it("投稿の前に、投稿先のチャンネルを conversations.info で bot token を付けて問い合わせる", async () => {
    mockSlack({ postMessage: slackResponse({ ok: true }), conversationsInfo: privateChannelInfo });

    await handler({ auth: { uid: "user-1" }, data: { content: "要望" } });

    expect(mockFetch.mock.calls[0][0]).toBe("https://slack.com/api/conversations.info?channel=C0C0LRV6CHX");
    expect(mockFetch.mock.calls[0][1].headers).toEqual({ authorization: "Bearer test-bot-token" });
    expect(mockFetch.mock.calls[1][0]).toBe("https://slack.com/api/chat.postMessage");
  });

  it.each([
    ["公開チャンネル", slackResponse({ ok: true, channel: { is_private: false } })],
    ["is_private の無い応答", slackResponse({ ok: true, channel: {} })],
    ["scope の不足 (missing_scope)", slackResponse({ ok: false, error: "missing_scope" })],
    ["ok が false の応答 (channel.is_private は true)", slackResponse({ ok: false, error: "missing_scope", channel: { is_private: true } })],
    ["HTTP のエラー", slackResponse({ ok: true, channel: { is_private: true } }, 503)],
  ])("投稿先が非公開と確かめられない時 (%s)、要望を Slack に投稿せずエラーチャンネルへ通知して 500 を返す", async (_label, conversationsInfo) => {
    mockSlack({ postMessage: slackResponse({ ok: true }), conversationsInfo });

    expect(await handler({ auth: { uid: "user-1" }, data: { content: "要望", emailAddress: "test@example.com" } })).toEqual({
      result: "NG",
      statusCode: 500,
      error: { message: "機能要望を送れませんでした" },
    });
    expect(postMessageCallCount()).toBe(0);
    expect(mockReport).toHaveBeenCalledWith("user-1", "submitFeatureRequest", expect.any(Error));
    // 送れなかった理由の詳細 (送り先のチャンネル ID) は画面に出さず、ログとエラーチャンネルへの通知にだけ残す
    const detailMessage = "Slack の送り先 C0C0LRV6CHX が非公開チャンネルだと確かめられないため、機能要望を送りませんでした";
    expect(jest.requireMock("firebase-functions").logger.error).toHaveBeenCalledWith(
      "slack post failed",
      expect.objectContaining({ message: detailMessage })
    );
    expect(mockReport.mock.calls[0][2].message).toBe(detailMessage);
  });

  it("conversations.info への通信が失敗した時、要望を Slack に投稿せず 500 を返す", async () => {
    mockSlack({ postMessage: slackResponse({ ok: true }), conversationsInfo: new Error("network down") });

    expect(await handler({ auth: { uid: "user-1" }, data: { content: "要望" } })).toEqual({
      result: "NG",
      statusCode: 500,
      error: { message: "機能要望を送れませんでした" },
    });
    expect(postMessageCallCount()).toBe(0);
    expect(mockReport).toHaveBeenCalledWith("user-1", "submitFeatureRequest", expect.any(Error));
  });

  it("メールアドレスが空文字の時、[Email] の行を送らない", async () => {
    mockSlack({ postMessage: slackResponse({ ok: true }), conversationsInfo: privateChannelInfo });

    await handler({ auth: { uid: "user-1" }, data: { content: "要望", emailAddress: "" } });

    expect(postedBody().text).toBe(
      ["💡 新規機能要望", "", "[UserID] user-1", "━━━━━━━━━━━━━━━━━━━━", "内容:", "要望", "━━━━━━━━━━━━━━━━━━━━"].join("\n")
    );
  });

  it("内容のメンション・リンクの記法を Slack の制御構文として解釈させないようエスケープして送る", async () => {
    mockSlack({ postMessage: slackResponse({ ok: true }), conversationsInfo: privateChannelInfo });

    await handler({ auth: { uid: "user-1" }, data: { content: "<!channel> A&B <https://example.com|x>" } });

    expect(postedBody().text).toContain("&lt;!channel&gt; A&amp;B &lt;https://example.com|x&gt;");
  });

  it("絵文字だけで 5000 文字の本文は、アプリの文字数の数え方と同じく上限内として受け付ける", async () => {
    mockSlack({ postMessage: slackResponse({ ok: true }), conversationsInfo: privateChannelInfo });

    const response = await handler({ auth: { uid: "user-1" }, data: { content: "😀".repeat(5000) } });

    expect(response.statusCode).toBe(200);
  });

  it("5001 文字の本文は 400 を返す", async () => {
    const response = await handler({ auth: { uid: "user-1" }, data: { content: "あ".repeat(5001) } });

    expect(response.statusCode).toBe(400);
    expect(mockFetch).not.toHaveBeenCalled();
  });

  it("アプリの判定を通るメールアドレス (末尾が 1 文字) は受け付ける", async () => {
    mockSlack({ postMessage: slackResponse({ ok: true }), conversationsInfo: privateChannelInfo });

    const response = await handler({ auth: { uid: "user-1" }, data: { content: "要望", emailAddress: "a@b.c" } });

    expect(response.statusCode).toBe(200);
  });

  it("@ を含まないメールアドレスは 400 を返す", async () => {
    const response = await handler({ auth: { uid: "user-1" }, data: { content: "要望", emailAddress: "invalid" } });

    expect(response.statusCode).toBe(400);
  });

  it("未認証の時、Slack に送らず 401 を返す", async () => {
    const response = await handler({ auth: null, data: { content: "要望" } });

    expect(response.statusCode).toBe(401);
    expect(mockFetch).not.toHaveBeenCalled();
  });

  it("内容が空の時、Slack に送らず 400 を返す", async () => {
    const response = await handler({ auth: { uid: "user-1" }, data: { content: "" } });

    expect(response.statusCode).toBe(400);
    expect(mockFetch).not.toHaveBeenCalled();
  });

  it("Slack への送信に失敗した時、エラーチャンネルへ通知して 500 を返す", async () => {
    mockSlack({ postMessage: new Error("webhook down"), conversationsInfo: privateChannelInfo });

    const response = await handler({ auth: { uid: "user-1" }, data: { content: "要望" } });

    expect(response).toEqual({ result: "NG", statusCode: 500, error: { message: "機能要望を送れませんでした" } });
    expect(mockReport).toHaveBeenCalledWith("user-1", "submitFeatureRequest", expect.any(Error));
  });

  it("Slack が ok: false を返した時 (bot がチャンネルにいない等)、エラーチャンネルへ通知して 500 を返す", async () => {
    mockSlack({ postMessage: slackResponse({ ok: false, error: "not_in_channel" }), conversationsInfo: privateChannelInfo });

    expect(await handler({ auth: { uid: "user-1" }, data: { content: "要望" } })).toEqual({
      result: "NG",
      statusCode: 500,
      error: { message: "機能要望を送れませんでした" },
    });
    // Slack の API のエラーは画面に出さず、エラーチャンネルへの通知にだけ残す
    expect(mockReport.mock.calls[0][2].message).toBe("Slack chat.postMessage に失敗しました (設定を直すまで再試行しない): not_in_channel");
  });

  it("Slack が HTTP のエラーを返した時、500 を返す", async () => {
    mockSlack({ postMessage: slackResponse({ ok: false }, 503), conversationsInfo: privateChannelInfo });

    expect(await handler({ auth: { uid: "user-1" }, data: { content: "要望" } })).toEqual({
      result: "NG",
      statusCode: 500,
      error: { message: "機能要望を送れませんでした" },
    });
  });

  it("エラーチャンネルへの通知も失敗した時も、500 を返す", async () => {
    mockSlack({ postMessage: new Error("webhook down"), conversationsInfo: privateChannelInfo });
    mockReport.mockRejectedValue(new Error("report down"));

    const response = await handler({ auth: { uid: "user-1" }, data: { content: "要望" } });

    expect(response).toEqual({ result: "NG", statusCode: 500, error: { message: "機能要望を送れませんでした" } });
  });

  it("エラーチャンネルへの通知が応答しない時も、10 秒で待つのをやめて 500 を返す", async () => {
    jest.useFakeTimers();
    mockSlack({ postMessage: new Error("webhook down"), conversationsInfo: privateChannelInfo });
    mockReport.mockReturnValue(new Promise(() => undefined));

    const responsePromise = handler({ auth: { uid: "user-1" }, data: { content: "要望" } });
    await jest.advanceTimersByTimeAsync(10000);

    expect(await responsePromise).toEqual({ result: "NG", statusCode: 500, error: { message: "機能要望を送れませんでした" } });
    jest.useRealTimers();
  });
});
