import { getAdminClient, getCallerUid } from "../_shared/client.ts";
import { errorResponse, handleCors, jsonResponse } from "../_shared/cors.ts";
import { executeRoomAction, play, view } from "./rules.mjs";

type Member = {uid: string; name: string};
type BackendRoom = {
  id: string; code: string; version: number; seats: number; scoring: string;
  title: string; challengeMode: string; target: number; lastAction: string | null; lastActor: string | null; members: Member[]; table: Parameters<typeof play>[0] | null;
};
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function randomIndex(n: number) {
  const sample = new Uint32Array(1);
  const limit = Math.floor(0x100000000 / n) * n;
  do crypto.getRandomValues(sample); while (sample[0] >= limit);
  return sample[0] % n;
}
function shuffledDeck() {
  const deck = Array.from({length: 52}, (_, i) => i);
  for (let i = 51; i > 0; i--) {
    const j = randomIndex(i + 1);
    [deck[i], deck[j]] = [deck[j], deck[i]];
  }
  return deck;
}
function code() {
  const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  return Array.from({length: 8}, () => alphabet[randomIndex(alphabet.length)]).join("");
}
function clientView(room: BackendRoom, uid: string) {
  const seat = room.members.findIndex((p) => p.uid === uid);
  if (seat < 0) throw new Error("basra_forbidden");
  return {
    id: room.id, code: room.code, version: room.version, seats: room.seats,
    scoring: room.scoring, target: room.target, title: room.title, challengeMode: room.challengeMode, seat, names: room.members.map((p) => p.name),
    table: view(room.table, seat),
  };
}

Deno.serve(async (req) => {
  const cors = handleCors(req);
  if (cors) return cors;
  if (req.method !== "POST") return errorResponse("طريقة الطلب غير مسموحة", "method_not_allowed", 405);
  try {
    const admin = getAdminClient();
    const actor = await getCallerUid(req, admin);
    const body = await req.json();
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return errorResponse("طلب غير صالح", "basra_invalid", 400);
    }
    async function call(fields: Record<string, unknown>): Promise<BackendRoom> {
      const {data, error} = await admin.rpc("rpc_basra_room", {p: {...fields, actor}});
      if (error) throw new Error(error.code === "23505" ? "basra_code_collision" : error.message);
      return data as BackendRoom;
    }
    const op = body.op;
    if (op === "create") {
      if (![2, 4].includes(body.seats) || !["traditional", "count"].includes(body.scoring) ||
          !Number.isInteger(body.target) || body.target < 25 || body.target > 500) {
        return errorResponse("إعدادات القعدة غير صالحة", "basra_invalid", 400);
      }
      for (let i = 0; i < 4; i++) {
        try {
          const room = await call({op, code: code(), name: String(body.name ?? "").slice(0, 72),
            seats: body.seats, scoring: body.scoring, target: body.target,
            title: String(body.title ?? "").slice(0, 72),
            visibility: body.visibility === "public" ? "public" : "private",
            challengeMode: ["every_round", "friends"].includes(body.challengeMode)
              ? body.challengeMode : "disabled"});
          return jsonResponse(clientView(room, actor));
        } catch (error) {
          if (!(error instanceof Error) || error.message !== "basra_code_collision") throw error;
        }
      }
      return errorResponse("جرّب تاني بعد لحظة", "basra_busy", 503);
    }
    if (op === "join") {
      const invite = String(body.code ?? "").trim().toUpperCase();
      if (!/^[A-Z2-9]{8}$/.test(invite)) return errorResponse("راجع كود القعدة", "basra_invalid", 400);
      return jsonResponse(clientView(await call({op, code: invite, name: String(body.name ?? "").slice(0, 72)}), actor));
    }
    const roomId = String(body.roomId ?? "");
    if (!uuid.test(roomId)) return errorResponse("راجع بيانات القعدة", "basra_invalid", 400);
    if (op === "join_public") {
      return jsonResponse(clientView(await call({op, roomId, name: String(body.name ?? "").slice(0, 72)}), actor));
    }
    if (op === "leave" || op === "send_chat") {
      return jsonResponse(await call({op, roomId, text: body.text}));
    }
    const room = await call({op: "read", roomId});
    if (op === "read") return jsonResponse(clientView(room, actor));
    if (!["start", "next", "move", "challenge"].includes(op) || !uuid.test(body.actionId ?? "") ||
        !Number.isInteger(body.version)) return errorResponse("الحركة غير صالحة", "basra_invalid", 400);
    if (room.lastAction === body.actionId && room.lastActor === actor) return jsonResponse(clientView(room, actor));
    const table = executeRoomAction(room, actor, body, shuffledDeck);
    return jsonResponse(clientView(await call({
      op: "save", roomId, version: room.version, table, actionId: body.actionId,
    }), actor));
  } catch (error) {
    const message = error instanceof Error ? error.message : "";
    const status = message.includes("basra_forbidden") ? 403 :
      message.includes("basra_missing") ? 404 :
      message.includes("basra_stale") || message.includes("basra_full") ? 409 :
      message.includes("basra_rate_limited") ? 429 :
      message === "invalid move" || message === "invalid deal" ? 400 :
      /auth|jwt|token/i.test(message) ? 401 : 500;
    return errorResponse(
      status === 409 ? "القعدة اتغيّرت. حدّث الحالة وجرّب تاني." :
        status === 404 ? "القعدة دي مش موجودة" :
        status === 403 ? "الحركة دي مش متاحة لحسابك" :
        status === 400 ? "اختار ورقة ومجموعة التقاط صالحة" :
        status === 429 ? "قعدات كتير في وقت قصير. جرّب بعدين." :
        "تعذّر الاتصال بقعدة الباصرة",
      status === 409 ? "basra_conflict" : "basra_error", status);
  }
});
