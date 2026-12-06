// send-push Edge Function — recovered 2026-12-06 from the deployed bundle (version 2)
// of the live 'mymess' Supabase project. Logic is unchanged; formatting follows the bundle.
// Deploy: supabase functions deploy send-push --no-verify-jwt
// (the function verifies the caller itself: signed-in user + can_publish_notice + notice ownership)
// Required secret: FCM_SERVICE_ACCOUNT (Firebase service-account JSON). SUPABASE_URL,
// SUPABASE_ANON_KEY and SUPABASE_SERVICE_ROLE_KEY are provided by the platform.

import { createClient } from "npm:@supabase/supabase-js@2";
import { SignJWT, importPKCS8 } from "npm:jose@5";
// Sends a silent "sync" push (FCM) to the recipients of one notice.
// The phone then fetches the real content from Supabase itself, so no private text travels through FCM.
// Authentication is done here: the caller must be signed in and allowed to publish notices (admin or permitted manager).
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type"
};
function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...cors,
      "Content-Type": "application/json"
    }
  });
}
async function fcmAccessToken(sa) {
  const tokenUri = sa.token_uri ?? "https://oauth2.googleapis.com/token";
  const key = await importPKCS8(sa.private_key, "RS256");
  const jwt = await new SignJWT({
    scope: "https://www.googleapis.com/auth/firebase.messaging"
  }).setProtectedHeader({
    alg: "RS256",
    typ: "JWT"
  }).setIssuer(sa.client_email).setAudience(tokenUri).setIssuedAt().setExpirationTime("55m").sign(key);
  const res = await fetch(tokenUri, {
    method: "POST",
    headers: {
      "Content-Type": "application/x-www-form-urlencoded"
    },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt
    })
  });
  if (!res.ok) throw new Error("oauth_failed");
  const data = await res.json();
  return data.access_token;
}
Deno.serve(async (req)=>{
  if (req.method === "OPTIONS") return new Response("ok", {
    headers: cors
  });
  try {
    const url = Deno.env.get("SUPABASE_URL");
    const anon = Deno.env.get("SUPABASE_ANON_KEY");
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const authHeader = req.headers.get("Authorization") ?? "";
    const token = authHeader.replace(/^Bearer\s+/i, "");
    if (!token) return json({
      error: "unauthorized"
    }, 401);
    const userClient = createClient(url, anon, {
      global: {
        headers: {
          Authorization: authHeader
        }
      },
      auth: {
        persistSession: false
      }
    });
    const { data: userData, error: userErr } = await userClient.auth.getUser(token);
    if (userErr || !userData?.user) return json({
      error: "unauthorized"
    }, 401);
    const { data: allowed } = await userClient.rpc("can_publish_notice");
    if (allowed !== true) return json({
      error: "forbidden"
    }, 403);
    const body = await req.json().catch(()=>({}));
    const noticeId = body?.notice_id;
    if (typeof noticeId !== "string" || !/^[0-9a-fA-F-]{36}$/.test(noticeId)) return json({
      error: "invalid_request"
    }, 400);
    const admin = createClient(url, service, {
      auth: {
        persistSession: false
      }
    });
    // The caller may only push for notices they created themselves (admins may push for any notice).
    const { data: isAdmin } = await userClient.rpc("is_admin");
    const { data: notice } = await admin.from("notices").select("created_by").eq("id", noticeId).maybeSingle();
    if (!notice) return json({
      error: "not_found"
    }, 404);
    if (isAdmin !== true && notice.created_by !== userData.user.id) return json({
      error: "forbidden"
    }, 403);
    const saRaw = Deno.env.get("FCM_SERVICE_ACCOUNT");
    if (!saRaw) return json({
      error: "push_not_configured"
    }, 503);
    let sa;
    try {
      sa = JSON.parse(saRaw);
    } catch  {
      return json({
        error: "push_not_configured"
      }, 503);
    }
    const { data: recips } = await admin.from("notifications").select("user_id").eq("ref_id", noticeId).in("kind", [
      "NOTICE",
      "MEETING"
    ]);
    const userIds = [
      ...new Set((recips ?? []).map((r)=>r.user_id))
    ];
    if (userIds.length === 0) return json({
      recipients: 0,
      sent: 0,
      failed: 0,
      no_token: 0
    });
    const { data: tokens } = await admin.from("device_tokens").select("token,user_id").in("user_id", userIds);
    const list = tokens ?? [];
    const haveToken = new Set(list.map((t)=>t.user_id));
    const noToken = userIds.filter((id)=>!haveToken.has(id)).length;
    if (list.length === 0) return json({
      recipients: userIds.length,
      sent: 0,
      failed: 0,
      no_token: noToken
    });
    const accessToken = await fcmAccessToken(sa);
    let sent = 0;
    let failed = 0;
    const dead = [];
    for(let i = 0; i < list.length; i += 10){
      const batch = list.slice(i, i + 10);
      await Promise.all(batch.map(async (t)=>{
        const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
          method: "POST",
          headers: {
            Authorization: `Bearer ${accessToken}`,
            "Content-Type": "application/json"
          },
          body: JSON.stringify({
            message: {
              token: t.token,
              data: {
                type: "sync"
              },
              android: {
                priority: "HIGH",
                ttl: "3600s"
              }
            }
          })
        });
        if (res.ok) {
          sent++;
        } else {
          failed++;
          const text = await res.text();
          if (res.status === 404 || text.includes("UNREGISTERED")) dead.push(t.token);
        }
      }));
    }
    if (dead.length > 0) await admin.from("device_tokens").delete().in("token", dead);
    return json({
      recipients: userIds.length,
      sent,
      failed,
      no_token: noToken
    });
  } catch (_e) {
    return json({
      error: "server_error"
    }, 500);
  }
});
