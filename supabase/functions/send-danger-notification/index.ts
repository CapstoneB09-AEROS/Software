
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { importPKCS8, SignJWT } from "https://esm.sh/jose@5.9.6";

// ==========================================
// ENVIRONMENT VARIABLES
// ==========================================

const WEBHOOK_SECRET = Deno.env.get("WEBHOOK_SECRET") ?? "";

const FIREBASE_PROJECT_ID = Deno.env.get("FIREBASE_PROJECT_ID") ?? "";
const FIREBASE_CLIENT_EMAIL = Deno.env.get("FIREBASE_CLIENT_EMAIL") ?? "";

const FIREBASE_PRIVATE_KEY_RAW =
  Deno.env.get("FIREBASE_PRIVATE_KEY") ?? "";

const FIREBASE_PRIVATE_KEY = FIREBASE_PRIVATE_KEY_RAW
  .replace(/\\n/g, "\n")
  .trim();

const SUPABASE_URL =
  Deno.env.get("SUPABASE_URL") ?? Deno.env.get("SB_URL") ?? "";

const SUPABASE_SERVICE_ROLE_KEY =
  Deno.env.get("SB_SERVICE_ROLE_KEY") ?? "";

const FCM_SCOPE =
  "https://www.googleapis.com/auth/firebase.messaging";

// ==========================================
// VALIDATE ENVIRONMENT VARIABLES
// ==========================================

function validateEnvironment() {
  const required = {
    WEBHOOK_SECRET,
    FIREBASE_PROJECT_ID,
    FIREBASE_CLIENT_EMAIL,
    FIREBASE_PRIVATE_KEY,
    SUPABASE_URL,
    SUPABASE_SERVICE_ROLE_KEY,
  };

  const missing = Object.entries(required)
    .filter(([, value]) => !value)
    .map(([name]) => name);

  if (missing.length > 0) {
    throw new Error(
      `Environment variables belum lengkap: ${missing.join(", ")}`,
    );
  }
}

// ==========================================
// SUPABASE CLIENT
// ==========================================

const supabase = createClient(
  SUPABASE_URL || "https://placeholder.supabase.co",
  SUPABASE_SERVICE_ROLE_KEY || "placeholder-key",
);

// ==========================================
// RESPONSE HELPER
// ==========================================

function jsonResponse(
  data: Record<string, unknown>,
  status = 200,
) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "Content-Type": "application/json",
    },
  });
}

// ==========================================
// FIREBASE OAUTH ACCESS TOKEN
// ==========================================

async function getFirebaseAccessToken(): Promise<string> {
  validateEnvironment();

  const privateKey = await importPKCS8(
    FIREBASE_PRIVATE_KEY,
    "RS256",
  );

  const now = Math.floor(Date.now() / 1000);

  const assertion = await new SignJWT({
    scope: FCM_SCOPE,
  })
    .setProtectedHeader({
      alg: "RS256",
      typ: "JWT",
    })
    .setIssuer(FIREBASE_CLIENT_EMAIL)
    .setSubject(FIREBASE_CLIENT_EMAIL)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(privateKey);

  const response = await fetch(
    "https://oauth2.googleapis.com/token",
    {
      method: "POST",
      headers: {
        "Content-Type": "application/x-www-form-urlencoded",
      },
      body: new URLSearchParams({
        grant_type:
          "urn:ietf:params:oauth:grant-type:jwt-bearer",
        assertion,
      }),
    },
  );

  const result = await response.json();

  if (!response.ok) {
    console.error("Firebase OAuth error:", result);
    throw new Error(
      `Gagal mendapatkan Firebase access token. HTTP ${response.status}`,
    );
  }

  if (!result.access_token) {
    throw new Error("Firebase tidak mengembalikan access token");
  }

  return result.access_token;
}

// ==========================================
// GET DEVICE FCM TOKENS
// ==========================================

async function getDeviceTokens(
  deviceId: string,
): Promise<string[]> {
  const { data, error } = await supabase
    .from("device_token")
    .select("fcm_token")
    .eq("device_id", deviceId);

  if (error) {
    console.error("Gagal mengambil FCM token:", error);
    throw new Error(
      "Tidak dapat mengambil FCM token dari Supabase",
    );
  }

  return (data ?? [])
    .map((item) => item.fcm_token)
    .filter(
      (token): token is string =>
        typeof token === "string" && token.length > 0,
    );
}

// ==========================================
// SEND FCM NOTIFICATION
// ==========================================

async function sendFCMNotification(
  token: string,
  accessToken: string,
  notificationTitle: string,
  notificationBody: string,
  data: Record<string, string>,
) {
  const response = await fetch(
    `https://fcm.googleapis.com/v1/projects/${FIREBASE_PROJECT_ID}/messages:send`,
    {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${accessToken}`,
      },
      body: JSON.stringify({
        message: {
          token,
          notification: {
            title: notificationTitle,
            body: notificationBody,
          },
          data,
          android: {
            priority: "high",
            notification: {
              channel_id: "aeros_danger_channel",
              sound: "default",
            },
          },
        },
      }),
    },
  );

  const result = await response.json();

  if (!response.ok) {
    console.error("FCM send error:", result);

    throw new Error(
      `FCM gagal mengirim notifikasi. HTTP ${response.status}: ${
        result.error?.message ?? "Unknown error"
      }`,
    );
  }

  return result;
}

// ==========================================
// EDGE FUNCTION HANDLER
// ==========================================

serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("Method not allowed", {
      status: 405,
    });
  }

  // Memeriksa token rahasia webhook
  const authorization = req.headers.get("Authorization");

  if (
    !WEBHOOK_SECRET ||
    authorization !== `Bearer ${WEBHOOK_SECRET}`
  ) {
    return new Response("Unauthorized", {
      status: 401,
    });
  }

  try {
    validateEnvironment();

    const payload = await req.json();

    const oldRecord = payload.old_record;
    const newRecord = payload.record;

    if (!newRecord) {
      return jsonResponse({
        message: "Record tidak ditemukan",
      }, 400);
    }

    const oldStatus = String(
      oldRecord?.status ?? "",
    ).toLowerCase();

    const newStatus = String(
      newRecord.status ?? "",
    ).toLowerCase();

    const deviceId = newRecord.device_id;

    console.log("Device:", deviceId);
    console.log("Old status:", oldStatus);
    console.log("New status:", newStatus);

    // Kirim notifikasi setiap kali status terbaru adalah bahaya
    if (newStatus !== "bahaya") {
      console.log("Notifikasi dilewati karena status bukan bahaya");

      return jsonResponse({
        message: "Tidak perlu mengirim notifikasi",
        old_status: oldStatus,
        new_status: newStatus,
      });
    }

    console.log("Status bahaya terdeteksi. Memulai pengiriman FCM...");

    if (!deviceId) {
      throw new Error("Device ID tidak ditemukan");
    }

    // Mengambil token perangkat dari Supabase
    const tokens = await getDeviceTokens(deviceId);
    console.log("FCM token count:", tokens.length);

    if (tokens.length === 0) {
      return jsonResponse({
        message: "Tidak ada FCM token untuk perangkat",
        device_id: deviceId,
      });
    }

    // Mengambil access token Firebase
    const accessToken = await getFirebaseAccessToken();

    // Mengambil nilai sensor
    const co = newRecord.last_co_ppm ?? "-";
    const co2 = newRecord.last_co2_ppm ?? "-";

    const notificationTitle = "BAHAYA: AEROS";

    const notificationBody =
      `CO: ${co} ppm | CO2: ${co2} ppm. Segera lakukan tindakan pengamanan.`;

    // Data tambahan untuk aplikasi Flutter
    const notificationData = {
      status: "bahaya",
      tingkat: "bahaya",
      device_id: String(deviceId),
      co_ppm: String(co),
      co2_ppm: String(co2),
      title: notificationTitle,
      body: notificationBody,
    };

    // Mengirim notifikasi ke seluruh token perangkat
    const results = await Promise.allSettled(
      tokens.map((token) =>
        sendFCMNotification(
          token,
          accessToken,
          notificationTitle,
          notificationBody,
          notificationData,
        )
      ),
    );

    const successful = results.filter(
      (result) => result.status === "fulfilled",
    ).length;

    const failed = results.length - successful;

    console.log("FCM sent:", successful);
    console.log("FCM failed:", failed);

    return jsonResponse({
      message: "Proses pengiriman notifikasi selesai",
      device_id: deviceId,
      total_tokens: tokens.length,
      successful,
      failed,
      results: results.map((result) =>
        result.status === "fulfilled"
          ? {
            status: "success",
            response: result.value,
          }
          : {
            status: "failed",
            error: String(result.reason),
          }
      ),
    });
  } catch (error) {
    console.error("Edge Function error:", error);

    return jsonResponse({
      error: "Terjadi kesalahan pada Edge Function",
      details: error instanceof Error
        ? error.message
        : String(error),
    }, 500);
  }
});
