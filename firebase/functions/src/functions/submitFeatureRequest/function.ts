import functions = require("firebase-functions");
import { onCall } from "firebase-functions/v2/https";
import { z } from "zod";
import { OnCallResponse } from "../../core/response";
import { report } from "../../core/slack";
// 通知 bot での Slack への投稿は lib/crashlyticsAlert の 1 か所にまとめている (同じ bot token・同じ #medicalarm-notification に送る)
import { CRASHLYTICS_SLACK_CHANNEL, postToSlack, SLACK_BOT_TOKEN, SLACK_REQUEST_TIMEOUT_MS } from "../../lib/crashlyticsAlert";

/** 本文の文字数の上限。アプリのフォーム (lib/features/feature_request/page.dart の maxLength) と同じ値にする。 */
const contentMaxLength = 5000;

/**
 * アプリのフォームと同じメールアドレスの判定 (lib/features/feature_request/page.dart の validator)。
 * アプリが通した入力をサーバーが拒否すると、任意項目のメールアドレスのせいで要望全体が届かなくなるため揃える。
 */
const emailAddressPattern = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

/**
 * [text] の見た目の 1 文字 (書記素クラスタ) 単位の文字数が [limit] 以下なら true を返す。Flutter の TextField の maxLength は
 * 書記素クラスタで数えるため、UTF-16 のコード単位で数える String.length では絵文字が 2 以上に数えられ、アプリが通した本文を拒否してしまう。
 * 巨大な入力で全セグメントの配列を作るとメモリを使い切るため、上限を超えた時点で数えるのをやめる。
 */
function isWithinGraphemeLimit({ text, limit }: { text: string; limit: number }): boolean {
  const iterator = new Intl.Segmenter().segment(text)[Symbol.iterator]();
  for (let count = 0; !iterator.next().done; count += 1) {
    if (count >= limit) return false;
  }
  return true;
}

/** クライアントから送られてくる機能要望リクエスト。 */
const RequestSchema = z.object({
  /** 利用者が書いた要望の本文。空は受け付けず、上限はアプリのフォームと同じ [contentMaxLength] 文字。 */
  content: z
    .string()
    .min(1)
    .refine((content) => isWithinGraphemeLimit({ text: content, limit: contentMaxLength })),
  /** 返信先として利用者が任意で書いたメールアドレス。未入力の空文字は未指定として扱う。 */
  emailAddress: z
    .string()
    .regex(emailAddressPattern)
    .optional()
    .or(z.literal("").transform(() => undefined)),
  /**
   * 送信したアプリのバージョン (pubspec.yaml の version の名前部分。例: 202607.15.102935)。
   * 十数文字のため、余裕を持たせた 50 文字を上限にする。
   */
  appVersion: z.string().max(50).optional(),
  /** 送信した端末の OS。 */
  platform: z.enum(["iOS", "Android"]).optional(),
});

/**
 * ユーザー入力を Slack の mrkdwn の制御構文 (`<!channel>` などのメンションやリンク) として解釈させないよう、
 * Slack が求める `&`・`<`・`>` のエスケープをした文字列を返す (https://docs.slack.dev/messaging/formatting-message-text#escaping )。
 */
function escapeSlackText(text: string): string {
  return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

/**
 * 投稿先の CRASHLYTICS_SLACK_CHANNEL が非公開チャンネルだと conversations.info で確かめられた時だけ true を返す。
 * 要望の本文・メールアドレス・利用者の ID を、ワークスペースの参加者なら誰でも入って読める公開チャンネルへ送らないために使う。
 * 公開チャンネル・scope の不足 (missing_scope)・HTTP のエラーなど、非公開と確かめられない時はすべて false にする
 * (https://docs.slack.dev/reference/methods/conversations.info 。応答の channel.is_private で判定する)。
 */
async function isSlackChannelPrivate(): Promise<boolean> {
  const response = await fetch(`https://slack.com/api/conversations.info?channel=${CRASHLYTICS_SLACK_CHANNEL}`, {
    headers: { authorization: `Bearer ${SLACK_BOT_TOKEN.value()}` },
    signal: AbortSignal.timeout(SLACK_REQUEST_TIMEOUT_MS),
  });
  const body = (await response.json().catch(() => ({}))) as { ok?: boolean; channel?: { is_private?: boolean } };
  return response.ok && body.ok === true && body.channel?.is_private === true;
}

module.exports = onCall(
  {
    // Firestore を読まず Slack への HTTP の要求 2 回 (conversations.info と chat.postMessage) だけの処理のため、他の関数 (1GiB) より小さい Cloud Functions の既定値で足りる
    memory: "256MiB",
    region: "asia-northeast1",
    secrets: [SLACK_BOT_TOKEN],
  },
  async (req): Promise<OnCallResponse> => {
    const userID = req.auth?.uid;
    if (userID == null) {
      functions.logger.warn("auth user is not found");
      return {
        result: "NG",
        statusCode: 401,
        error: { message: "auth user is not found" },
      };
    }

    const parsed = RequestSchema.safeParse(req.data);
    if (!parsed.success) {
      functions.logger.warn("invalid feature request payload", parsed.error.flatten());
      return {
        result: "NG",
        statusCode: 400,
        error: { message: parsed.error.message },
      };
    }
    const { content, emailAddress, appVersion, platform } = parsed.data;

    const lines: string[] = ["💡 新規機能要望", "", `[UserID] ${userID}`];
    if (emailAddress) lines.push(`[Email] ${escapeSlackText(emailAddress)}`);
    if (appVersion) lines.push(`[AppVersion] ${escapeSlackText(appVersion)}`);
    if (platform) lines.push(`[Platform] ${platform}`);
    lines.push("━━━━━━━━━━━━━━━━━━━━", "内容:", escapeSlackText(content), "━━━━━━━━━━━━━━━━━━━━");

    try {
      if (!(await isSlackChannelPrivate())) {
        // 送り先のチャンネル ID と非公開の確かめは利用者の行動に関係しないため、画面に出す文言には含めずログにだけ残す
        functions.logger.error("feature request channel is not confirmed private", { channel: CRASHLYTICS_SLACK_CHANNEL });
        throw new Error("機能要望を送れませんでした");
      }
      await postToSlack(lines.join("\n"));
      functions.logger.info("feature request notified", { userID });
      return { result: "OK", statusCode: 200, data: { ok: true } };
    } catch (error) {
      functions.logger.error("slack post failed", error);
      try {
        // core/slack の report はタイムアウトを持たないため、エラー通知先が応答しない時も 500 の応答を返せるよう、
        // Slack への送信と同じ 10 秒で待つのをやめる
        await Promise.race([
          report(userID, "submitFeatureRequest", error),
          new Promise((_, reject) => setTimeout(() => reject(new Error("slack error report timed out")), 10000).unref()),
        ]);
      } catch (reportError) {
        // エラー通知の失敗で、クライアントへ返す 500 の応答を失わない
        functions.logger.error("slack error report failed", reportError);
      }
      return {
        result: "NG",
        statusCode: 500,
        error: {
          message: error instanceof Error ? error.message : String(error),
        },
      };
    }
  }
);
