import { handleCors, jsonResponse, errorResponse } from "../_shared/cors.ts";
import { getAdminClient, getCallerUid } from "../_shared/client.ts";
import { buildRtcToken, voiceUidFor } from "../_shared/agora_token.ts";

// Voice control plane. Audio itself flows peer-to-SD-RTN through Agora only;
// nothing is recorded, proxied, or stored here. Failures in this function are
// isolated from the `game` function so gameplay never depends on voice.

const TOKEN_TTL_SECONDS = 3600;
const MAX_MINUTES_PER_REPORT = 240;

function intEnv(name: string, fallback: number): number {
  const raw = Number(Deno.env.get(name));
  return Number.isFinite(raw) && raw > 0 ? raw : fallback;
}

function isUuid(value: unknown): value is string {
  return typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
}

Deno.serve(async (req: Request) => {
  const cors = handleCors(req);
  if (cors) return cors;
  if (req.method !== "POST") {
    return errorResponse("طريقة الطلب غير مسموحة", "method_not_allowed", 405);
  }

  try {
    const admin = getAdminClient();
    const uid = await getCallerUid(req, admin);

    let body: Record<string, unknown> = {};
    try {
      body = await req.json();
    } catch {
      body = {};
    }
    const action = String(body.action ?? "");

    if (action === "status") {
      const appId = Deno.env.get("AGORA_APP_ID");
      const cert = Deno.env.get("AGORA_APP_CERTIFICATE");
      return jsonResponse({ configured: Boolean(appId && cert) });
    }

    const roomId = String(body.roomId ?? "");
    if (!isUuid(roomId)) {
      return errorResponse("معرّف القعدة مطلوب", "invalid_argument", 400);
    }

    const { data: room, error: roomErr } = await admin
      .from("rooms")
      .select("id, host_id, voice_enabled, status")
      .eq("id", roomId)
      .maybeSingle();
    if (roomErr) throw roomErr;
    let basra = false;
    if (!room && action === "getToken") {
      const { data, error } = await admin.rpc("rpc_basra_voice", {p: {roomId, actor: uid}});
      if (error) throw error;
      basra = data === true;
    }
    if (!room && !basra) return errorResponse("القعدة دي مش موجودة", "not_found", 404);

    const { data: member, error: memberErr } = await admin
      .from("room_players")
      .select("user_id")
      .eq("room_id", roomId)
      .eq("user_id", uid)
      .maybeSingle();
    if (memberErr) throw memberErr;
    if (!member && !basra) {
      return errorResponse("إنت مش عضو في القعدة دي", "forbidden", 403);
    }

    switch (action) {
      case "getToken": {
        if (!basra && !room?.voice_enabled) {
          return errorResponse("صاحب القعدة قفل الصوت", "voice_disabled", 403);
        }
        const appId = Deno.env.get("AGORA_APP_ID");
        const certificate = Deno.env.get("AGORA_APP_CERTIFICATE");
        if (!appId || !certificate) {
          return errorResponse("خدمة الصوت لسه مش متفعّلة", "voice_unconfigured", 503);
        }

        const { data: usage } = await admin.rpc("rpc_voice_usage_month");
        const monthMinutes = Number(usage?.minutes ?? 0);
        const monthTokens = Number(usage?.tokens ?? 0);
        if (
          monthMinutes >= intEnv("AGORA_MONTHLY_MINUTES_CAP", 8000) ||
          monthTokens >= intEnv("AGORA_MONTHLY_TOKEN_CAP", 20000)
        ) {
          return errorResponse(
            "الصوت اتوقف مؤقتًا لحد الشهر الجاي لتفادي تكاليف إضافية",
            "voice_quota",
            429,
          );
        }

        const channelName = `room-${roomId}`;
        const agoraUid = voiceUidFor(uid);
        const token = await buildRtcToken({
          appId,
          appCertificate: certificate,
          channelName,
          uid: agoraUid,
          expireSeconds: TOKEN_TTL_SECONDS,
          canPublishAudio: true,
        });
        await admin.rpc("rpc_voice_usage_add", { p_tokens: 1, p_minutes: 0 });

        const { data: blocks } = await admin
          .from("voice_blocks")
          .select("blocked_id")
          .eq("user_id", uid);
        return jsonResponse({
          appId,
          token,
          channelName,
          uid: agoraUid,
          expiresInSeconds: TOKEN_TTL_SECONDS,
          blocked: (blocks ?? []).map((b: { blocked_id: string }) => b.blocked_id),
        });
      }

      case "setVoiceEnabled": {
        if (room?.host_id !== uid) {
          return errorResponse("صاحب القعدة بس يقدر يتحكم في الصوت", "forbidden", 403);
        }
        const enabled = body.enabled === true;
        const { error } = await admin
          .from("rooms")
          .update({ voice_enabled: enabled })
          .eq("id", roomId);
        if (error) throw error;
        return jsonResponse({ ok: true, voiceEnabled: enabled });
      }

      case "getRoomVoice": {
        return jsonResponse({ voiceEnabled: room?.voice_enabled === true });
      }

      case "block":
      case "unblock": {
        const target = body.targetUid;
        if (!isUuid(target) || target === uid) {
          return errorResponse("لاعب غير صالح", "invalid_argument", 400);
        }
        if (action === "block") {
          const { error } = await admin
            .from("voice_blocks")
            .upsert({ user_id: uid, blocked_id: target });
          if (error) throw error;
        } else {
          const { error } = await admin
            .from("voice_blocks")
            .delete()
            .eq("user_id", uid)
            .eq("blocked_id", target);
          if (error) throw error;
        }
        return jsonResponse({ ok: true });
      }

      case "report": {
        const target = body.targetUid;
        if (!isUuid(target) || target === uid) {
          return errorResponse("لاعب غير صالح", "invalid_argument", 400);
        }
        const reason = String(body.reason ?? "").slice(0, 300);
        const { error } = await admin.from("voice_reports").insert({
          room_id: roomId,
          reporter_id: uid,
          reported_id: target,
          reason,
        });
        if (error) throw error;
        return jsonResponse({ ok: true });
      }

      case "reportUsage": {
        const minutes = Math.min(
          Math.max(Number(body.minutes) || 0, 0),
          MAX_MINUTES_PER_REPORT,
        );
        if (minutes > 0) {
          await admin.rpc("rpc_voice_usage_add", { p_tokens: 0, p_minutes: minutes });
        }
        return jsonResponse({ ok: true });
      }

      default:
        return errorResponse("عملية غير معروفة", "unknown_action", 400);
    }
  } catch (err) {
    console.error("voice action failed", err);
    return errorResponse("خدمة الصوت مش متاحة دلوقتي", "voice_error", 500);
  }
});
