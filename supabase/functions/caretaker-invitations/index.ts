import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function reply(status: number, message?: string) {
  return Response.json(message ? { message } : { ok: true }, {
    status,
    headers: cors,
  });
}

function hex(bytes: Uint8Array) {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join(
    "",
  );
}

async function digest(email: string, password: string) {
  const bytes = new TextEncoder().encode(email + "\n" + password);
  return hex(new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)));
}

function validPassword(password: string) {
  return Array.from(password).length >= 8 &&
    new TextEncoder().encode(password).length <= 72 &&
    /[a-z]/.test(password) && /[A-Z]/.test(password) &&
    /[0-9]/.test(password) &&
    /[\x21-\x2F\x3A-\x40\x5B-\x60\x7B-\x7E]/.test(password);
}

function escapeHtml(value: string) {
  return value.replaceAll("&", "&amp;").replaceAll('"', "&quot;")
    .replaceAll("<", "&lt;").replaceAll(">", "&gt;");
}

async function issue(db: SupabaseClient, request: Request, email: string) {
  const token = request.headers.get("authorization")?.match(/^Bearer (\S+)$/i)
    ?.[1];
  if (!token) return reply(401, "Sign in as an administrator.");
  const { data: auth, error: authError } = await db.auth.getUser(token);
  if (authError || !auth.user) {
    return reply(401, "Sign in as an administrator.");
  }

  const apiKey = Deno.env.get("CARETAKER_RESEND_API_KEY");
  const sender = Deno.env.get("CARETAKER_EMAIL_FROM");
  const logo = Deno.env.get("CARETAKER_EMAIL_LOGO_URL");
  if (!apiKey || !sender || !logo?.startsWith("https://")) {
    return reply(503, "Caretaker email delivery is not configured.");
  }

  const temporaryPassword = "Sw1!" +
    hex(crypto.getRandomValues(new Uint8Array(16)));
  const { data: issued, error } = await db.rpc("issue_caretaker_invitation", {
    p_actor_id: auth.user.id,
    p_email: email,
    p_digest: await digest(email, temporaryPassword),
  });
  if (error?.code === "42501") {
    return reply(403, "Administrator access is required.");
  }
  if (error) return reply(503, "Could not prepare the invitation. Try again.");
  if (!issued) {
    return reply(
      409,
      "An account already uses this email, or its activation is in progress.",
    );
  }

  try {
    const sent = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: "Bearer " + apiKey,
        "Content-Type": "application/json",
      },
      signal: AbortSignal.timeout(10_000),
      body: JSON.stringify({
        from: sender,
        to: [email],
        subject: "Activate your SwineSense Caretaker account",
        text: "Open SwineSense and tap Activate Caretaker account. Enter " +
          email +
          " and your temporary password: " + temporaryPassword +
          ". Choose a new password before signing in. The temporary password expires in 24 hours.",
        html:
          `<div style="max-width:520px;margin:auto;padding:24px;background:#eaf7ec;color:#17492a;font-family:Arial,sans-serif">
          <img src="${
            escapeHtml(logo)
          }" alt="SwineSense" width="180" style="max-width:100%;height:auto">
          <h1 style="font-size:24px">Activate your Caretaker account</h1>
          <p>Open SwineSense and tap <strong>Activate Caretaker account</strong>. Enter your email and the temporary password below, then set a new password.</p>
          <p style="font-family:monospace;font-size:18px;overflow-wrap:anywhere">${temporaryPassword}</p>
          <p>This temporary password expires in 24 hours. If you were not expecting an invitation, you can ignore this email.</p>
        </div>`,
      }),
    });
    if (!sent.ok) {
      return reply(
        502,
        "Email delivery failed. Try sending the invitation again.",
      );
    }
  } catch {
    return reply(
      502,
      "Email delivery could not be confirmed. Try sending the invitation again.",
    );
  }
  return reply(200);
}

async function activate(
  db: SupabaseClient,
  email: string,
  body: Record<string, unknown>,
) {
  const temporaryPassword = body.temporaryPassword;
  const password = body.password;
  if (typeof password !== "string" || !validPassword(password)) {
    return reply(
      400,
      "Choose a password with at least eight characters, including upper and lowercase letters, a number, and a symbol.",
    );
  }
  if (
    typeof temporaryPassword !== "string" ||
    !/^Sw1![0-9a-f]{32}$/.test(temporaryPassword)
  ) {
    return reply(400, "The temporary password is invalid or expired.");
  }
  if (password === temporaryPassword) {
    return reply(400, "Choose a different password.");
  }
  const passwordDigest = await digest(email, temporaryPassword);
  const now = new Date();
  const claim = now.toISOString();
  const { data: invitation, error: claimError } = await db.from(
    "caretaker_invitations",
  )
    .update({ claimed_at: claim })
    .eq("email", email)
    .eq("password_digest", passwordDigest)
    .gt("expires_at", claim)
    .or(
      "claimed_at.is.null,claimed_at.lt." +
        new Date(now.getTime() - 300_000).toISOString(),
    )
    .select("email")
    .maybeSingle();
  if (claimError) {
    return reply(503, "Activation is temporarily unavailable. Try again.");
  }
  if (!invitation) {
    return reply(
      400,
      "The temporary password is invalid, expired, or already in use.",
    );
  }

  const { error } = await db.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    app_metadata: { caretaker_invitation_claim: claim },
    user_metadata: { username: email },
  });
  if (error) {
    await db.from("caretaker_invitations").update({ claimed_at: null })
      .eq("email", email).eq("password_digest", passwordDigest).eq(
        "claimed_at",
        claim,
      );
    if (error.code === "email_exists" || error.code === "user_already_exists") {
      return reply(
        409,
        "An account already uses this email. Sign in or reset its password.",
      );
    }
    if (error.code === "weak_password") {
      return reply(400, "Choose a stronger password.");
    }
    return reply(
      503,
      "Activation could not be confirmed. Try signing in or activate the account again.",
    );
  }
  return reply(200);
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response(null, { headers: cors });
  }
  if (request.method !== "POST") return reply(405, "Method not allowed.");

  try {
    const body = await request.json().catch(() => null);
    if (!body || typeof body.email !== "string") {
      return reply(400, "Enter a valid email address.");
    }
    const email = body.email.trim().toLowerCase();
    if (email.length > 254 || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) {
      return reply(400, "Enter a valid email address.");
    }
    const db = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
      { auth: { persistSession: false, autoRefreshToken: false } },
    );
    if (body.action === "issue") return await issue(db, request, email);
    if (body.action === "activate") return await activate(db, email, body);
    return reply(400, "Unknown action.");
  } catch {
    return reply(
      503,
      "The invitation service is temporarily unavailable. Try again.",
    );
  }
});
