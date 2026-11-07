import { createClient } from "npm:@supabase/supabase-js@2";
import { GoogleAuth } from "npm:google-auth-library@9";

// Called by a private scheduled job, never by the mobile application.
Deno.serve(async (request) => {
  const secret = Deno.env.get("TEMPERATURE_MONITOR_SECRET");
  if (request.method !== "POST" || !secret ||
      request.headers.get("authorization") !== `Bearer ${secret}`) {
    return new Response("Unauthorized", { status: 401 });
  }
  let stage = "firebase_configuration";
  try {
    const credentials = JSON.parse(Deno.env.get("FIREBASE_SERVICE_ACCOUNT") ?? "{}");
    const project = credentials.project_id;
    if (!project || !credentials.client_email || !credentials.private_key) {
      throw new Error("Firebase service account is not configured");
    }
    const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    stage = "firebase_authorization";
    const auth = new GoogleAuth({ credentials, scopes: ["https://www.googleapis.com/auth/firebase.messaging"] });
    const access = await auth.getAccessToken();
    if (!access) throw new Error("Firebase authorization unavailable");
    stage = "queue_claim";
    const { data, error } = await db.rpc("claim_temperature_push");
    if (error) throw error;
    let sent = 0, retry = 0, invalid = 0;
    for (const item of data ?? []) {
      const isHot = item.alert_kind === "hot";
      const title = isHot ? "High farm temperature" : "Temperature sensor unavailable";
      const body = isHot
        ? `Farm temperature is ${Number(item.temperature).toFixed(1)}°C. Open cooling controls and check the pigs.`
        : "No recent temperature readings. Check the ESP32 and sensor.";
      let result = "retry";
      try {
        const response = await fetch(`https://fcm.googleapis.com/v1/projects/${project}/messages:send`, {
          method: "POST",
          headers: { authorization: `Bearer ${access}`, "content-type": "application/json" },
          body: JSON.stringify({ message: {
            token: item.push_token,
            notification: { title, body },
            data: { type: "temperature_alert", route: "/app/sensors/temperature" },
            android: { priority: "high", notification: { channel_id: "temperature_alerts", tag: `temperature_${item.alert_kind}` } },
          } }),
        });
        if (response.ok) result = "sent";
        else {
          const details = await response.json().catch(() => ({}));
          if (response.status === 404 && details?.error?.details?.some((d: { errorCode?: string }) => d.errorCode === "UNREGISTERED")) result = "invalid";
        }
      } catch (_) { /* Lease is released below for retry. */ }
      stage = "queue_completion";
      const done = await db.rpc("complete_temperature_push", { p_id: item.delivery_id, p_result: result });
      if (done.error) throw done.error;
      if (result === "sent") sent++; else if (result === "invalid") invalid++; else retry++;
    }
    return Response.json({ sent, retry, invalid });
  } catch (_) {
    // Do not log errors that could echo service-account or device-token data.
    console.error(`Temperature push run failed at ${stage}.`);
    return Response.json({ error: "Temperature push unavailable", stage }, { status: 500 });
  }
});
