import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-hub-signature-256",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
const env = (key: string) => Deno.env.get(key) || "";
const digits = (v: string) => v.replace(/[^0-9]/g, "");
const e164 = (v: string) => {
  let d = digits(v);
  if (d.length === 10) d = "91" + d;
  else if (d.length === 11 && d.startsWith("0")) d = "91" + d.slice(1);
  if (d.length < 8 || d.length > 15) return "";
  return "+" + d;
};
const stopWords = new Set(["stop","unsubscribe","cancel","end","quit","no more","dont message","don't message","do not message","band karo","mat bhejo","message mat bhejo","mana","नहीं भेजें","बंद करो","मैसेज मत भेजो","nahi chahiye","नहीं चाहिए","मत भेजो"]);
const isOptOut = (text: string) => {
  const t = text.trim().toLowerCase().replace(/\s+/g, " ");
  return stopWords.has(t) || /^(stop|unsubscribe|no\s+more|don't\s+send|do not send|band\s+karo|band|mat\s+bhejo|mat\s+bhejna|message\s+mat\s+bhejo|message\s+mat\s+bhejna|nahi\s+chahiye|nahi\s+bhejo|nahi\s+bhejna|mana\b|please\s+stop)\b/i.test(t) || /(मैसेज मत भेजो|मैसेज मत भेजना|मत भेजो|मत भेजना|अब मत भेजना|नहीं भेजना|नहीं चाहिए|बंद करो)/.test(t);
};
const graphBase = () => {
  const version = env("META_GRAPH_API_VERSION");
  if (!version) throw new Error("META_GRAPH_API_VERSION secret is missing");
  return "https://graph.facebook.com/" + version;
};
const metaHeaders = () => ({ Authorization: "Bearer " + env("META_WHATSAPP_ACCESS_TOKEN"), "Content-Type": "application/json" });
async function metaTemplates() {
  const token = env("META_WHATSAPP_ACCESS_TOKEN");
  const waba = env("META_WHATSAPP_BUSINESS_ACCOUNT_ID");
  if (!token || !waba) throw new Error("WhatsApp access token or WABA ID secret is missing");
  const r = await fetch(graphBase() + "/" + encodeURIComponent(waba) + "/message_templates?fields=name,status,language,category,components&limit=100", { headers: metaHeaders() });
  const data = await r.json();
  if (!r.ok) throw new Error(data?.error?.message || "Meta template lookup failed");
  return (data.data || []).filter((t: any) => {
    if (t.status !== "APPROVED") return false;
    const components = t.components || [];
    const header = components.find((x: any) => x.type === "HEADER");
    if (header && header.format && header.format !== "TEXT") return false;
    return components.every((x: any) => x.type === "BODY" || !/\{\{[0-9]+\}\}/.test(JSON.stringify(x)));
  });
}
async function verifyAdmin(req: Request) {
  const auth = req.headers.get("Authorization") || "";
  const jwt = auth.replace(/^Bearer\s+/i, "");
  if (!jwt) throw new Error("Sign-in required");
  const url = env("SUPABASE_URL");
  const service = env("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !service) throw new Error("Supabase function secrets are missing");
  const admin = createClient(url, service, { auth: { persistSession: false } });
  const { data: { user }, error } = await admin.auth.getUser(jwt);
  if (error || !user) throw new Error("Session is invalid");
  const { data: profile } = await admin.from("profiles").select("platform_role").eq("id", user.id).maybeSingle();
  if (profile?.platform_role !== "super_admin") throw new Error("Super Admin access required");
  return { admin, user };
}
async function updateCampaignCounts(admin: any, campaignId: string) {
  const { data: recs } = await admin.from("whatsapp_campaign_recipients").select("status").eq("campaign_id", campaignId);
  const all = recs || [];
  const count = (s: string[]) => all.filter((r: any) => s.includes(r.status)).length;
  const pending = count(["pending","sending"]);
  const sent = count(["sent","delivered","read"]);
  const delivered = count(["delivered","read"]);
  const read = count(["read"]);
  const failed = count(["failed","opted_out"]);
  const status = pending ? "sending" : failed ? (sent ? "completed_with_errors" : "failed") : "completed";
  await admin.from("whatsapp_campaigns").update({
    sent_count: sent, delivered_count: delivered, read_count: read, failed_count: failed,
    status, completed_at: pending ? null : new Date().toISOString()
  }).eq("id", campaignId);
}
async function webhook(req: Request) {
  if (req.method === "GET") {
    const u = new URL(req.url);
    const mode = u.searchParams.get("hub.mode");
    const token = u.searchParams.get("hub.verify_token");
    const challenge = u.searchParams.get("hub.challenge");
    if (mode === "subscribe" && token && token === env("META_WEBHOOK_VERIFY_TOKEN")) {
      return new Response(challenge || "", { status: 200, headers: cors });
    }
    return new Response("Forbidden", { status: 403, headers: cors });
  }
  const raw = await req.text();
  const secret = env("META_APP_SECRET");
  const signature = req.headers.get("x-hub-signature-256") || "";
  if (!secret || !signature.startsWith("sha256=")) return new Response("Unauthorized", { status: 401, headers: cors });
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mac = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(raw)));
  const hex = [...mac].map(b => b.toString(16).padStart(2,"0")).join("");
  const expectedSignature = "sha256=" + hex;
  if (signature.length !== expectedSignature.length) return new Response("Unauthorized", { status: 401, headers: cors });
  let signatureDiff = 0;
  for (let i = 0; i < signature.length; i++) signatureDiff |= signature.charCodeAt(i) ^ expectedSignature.charCodeAt(i);
  if (signatureDiff !== 0) return new Response("Unauthorized", { status: 401, headers: cors });
  const payload = JSON.parse(raw);
  const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } });
  for (const entry of payload.entry || []) for (const change of entry.changes || []) {
    const value = change.value || {};
    for (const msg of value.messages || []) {
      const textBody = msg.text?.body || "";
      if (isOptOut(textBody)) {
        const phone = e164(msg.from || "");
        if (phone) {
          const { data: shops } = await admin.from("shops").select("id,phone");
          for (const shop of shops || []) {
            if (e164(shop.phone || "") !== phone) continue;
            await admin.from("whatsapp_shop_preferences").upsert({
              shop_id: shop.id, phone_e164: phone, consent_status: "opted_out",
              opted_out_at: new Date().toISOString(), consent_source: "inbound_whatsapp_stop",
              consent_evidence: textBody.slice(0,500), updated_at: new Date().toISOString()
            }, { onConflict: "shop_id" });
          }
        }
      }
    }
    for (const status of value.statuses || []) {
      const patch: Record<string, unknown> = { updated_at: new Date().toISOString() };
      if (status.status === "delivered") { patch.status = "delivered"; patch.delivered_at = new Date().toISOString(); }
      else if (status.status === "read") { patch.status = "read"; patch.read_at = new Date().toISOString(); }
      else if (status.status === "failed") { patch.status = "failed"; patch.error_code = String(status.errors?.[0]?.code || "META_ERROR"); patch.error_message = String(status.errors?.[0]?.title || "Meta send failed").slice(0,500); }
      else continue;
      const { data: recipient } = await admin.from("whatsapp_campaign_recipients").select("campaign_id").eq("meta_message_id", status.id).maybeSingle();
      await admin.from("whatsapp_campaign_recipients").update(patch).eq("meta_message_id", status.id);
      if (recipient?.campaign_id) await updateCampaignCounts(admin, recipient.campaign_id);
    }
  }
  return new Response("EVENT_RECEIVED", { status: 200, headers: cors });
}
Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const url = new URL(req.url);
  if (url.pathname.endsWith("/whatsapp-campaigns") && req.method === "GET" && url.searchParams.has("hub.mode")) return webhook(req);
  if (url.pathname.endsWith("/whatsapp-campaigns") && req.method === "POST" && req.headers.has("x-hub-signature-256")) return webhook(req);
  if (url.pathname.endsWith("/whatsapp-campaigns") && req.method === "GET" && url.searchParams.has("hub.challenge")) return webhook(req);
  try {
    const { admin, user } = await verifyAdmin(req);
    const body = req.method === "POST" ? await req.json() : {};
    const action = body.action || url.searchParams.get("action") || "list";
    if (action === "list") {
      const [{ data: shops, error: se }, { data: prefs }, { data: campaigns }] = await Promise.all([
        admin.from("shops").select("id,name,phone,status,is_published,industry_category,created_at").order("created_at",{ascending:false}),
        admin.from("whatsapp_shop_preferences").select("*"),
        admin.from("whatsapp_campaigns").select("*").order("created_at",{ascending:false}).limit(50)
      ]);
      if (se) throw se;
      return json({ shops: shops || [], preferences: prefs || [], campaigns: campaigns || [] });
    }
    if (action === "templates") return json({ templates: await metaTemplates() });
    if (action === "set_category") {
      const category = String(body.category || "").trim().slice(0,80);
      if (!body.shop_id || !category) throw new Error("Shop and category are required");
      const { error } = await admin.from("shops").update({ industry_category: category }).eq("id", body.shop_id);
      if (error) throw error;
      return json({ ok: true });
    }
    if (action === "set_preference") {
      const shopId = String(body.shop_id || "");
      const status = String(body.consent_status || "");
      if (!shopId || !["opted_in","opted_out","unknown"].includes(status)) throw new Error("Invalid shop preference");
      const { data: shop, error: shopError } = await admin.from("shops").select("id,phone").eq("id",shopId).single();
      if (shopError || !shop) throw new Error("Shop not found");
      const phone = e164(shop.phone || "");
      if (!phone) throw new Error("Shop phone is not a valid international number; add country code and retry");
      if (status === "opted_in" && (!String(body.consent_source || "").trim() || !String(body.consent_evidence || "").trim())) throw new Error("Opt-in requires source and evidence");
      const { error } = await admin.from("whatsapp_shop_preferences").upsert({
        shop_id: shopId, phone_e164: phone, consent_status: status,
        consent_source: String(body.consent_source || "").slice(0,160) || null,
        consent_evidence: String(body.consent_evidence || "").slice(0,500) || null,
        consent_recorded_at: status === "opted_in" ? new Date().toISOString() : null,
        opted_out_at: status === "opted_out" ? new Date().toISOString() : null,
        updated_by: user.id, updated_at: new Date().toISOString()
      }, { onConflict: "shop_id" });
      if (error) throw error;
      return json({ ok: true });
    }
    if (action === "create_campaign") {
      const ids = Array.isArray(body.shop_ids) ? [...new Set(body.shop_ids.map(String))] : [];
      if (!ids.length || ids.length > 25) throw new Error("Select between 1 and 25 shops per campaign");
      const campaignName = String(body.campaign_name || "").trim().slice(0,120);
      const templateName = String(body.template_name || "").trim();
      const language = String(body.template_language || "").trim();
      if (!campaignName || !templateName || !language) throw new Error("Campaign name and approved template are required");
      const templates = await metaTemplates();
      const template = templates.find((t: any) => t.name === templateName && t.language === language);
      if (!template) throw new Error("This template is not currently APPROVED in Meta");
      const bodyComponent = (template.components || []).find((c: any) => c.type === "BODY");
      const bodyText = String(bodyComponent?.text || "");
      const nums = [...bodyText.matchAll(/\{\{([0-9]+)\}\}/g)].map(m => Number(m[1]));
      const vars = body.variable_map || {};
      const [{ data: shops, error: shopError }, { data: prefs, error: prefError }] = await Promise.all([
        admin.from("shops").select("id,name,phone,industry_category,status,is_published").in("id",ids),
        admin.from("whatsapp_shop_preferences").select("shop_id,phone_e164,consent_status").in("shop_id",ids)
      ]);
      if (shopError) throw shopError;
      if (prefError) throw prefError;
      const prefMap = new Map((prefs || []).map((p: any) => [p.shop_id,p]));
      const recipients = (shops || []).map((shop: any) => {
        const pref = prefMap.get(shop.id) as any;
        if (!pref || pref.consent_status !== "opted_in") throw new Error(shop.name + ": marketing consent not recorded");
        if (shop.status !== "active") throw new Error(shop.name + ": shop is not active");
        if (!pref.phone_e164) throw new Error(shop.name + ": valid WhatsApp phone missing");
        if (e164(shop.phone || "") !== pref.phone_e164) throw new Error(shop.name + ": phone number changed; record consent again for the current number");
        const parameters = nums.map((n: number) => {
          const raw = vars[String(n)] ?? (n === 1 ? "__SHOP_NAME__" : "");
          if (raw === "__SHOP_NAME__") return shop.name;
          if (!String(raw).trim()) throw new Error("Template variable {{"+n+"}} needs a value");
          return String(raw).slice(0,1024);
        });
        return { shop_id: shop.id, shop_name: shop.name, industry_category: shop.industry_category, phone_e164: pref.phone_e164, template_parameters: parameters };
      });
      const { data: campaign, error: campaignError } = await admin.from("whatsapp_campaigns").insert({
        campaign_name: campaignName, template_name: templateName, template_language: language,
        template_category: template.category || "MARKETING", template_body: bodyText,
        status: "queued", recipient_count: recipients.length, created_by: user.id
      }).select("*").single();
      if (campaignError) throw campaignError;
      const { error: recipientError } = await admin.from("whatsapp_campaign_recipients").insert(recipients.map(r => ({ ...r, campaign_id: campaign.id })));
      if (recipientError) {
        await admin.from("whatsapp_campaigns").delete().eq("id",campaign.id);
        throw recipientError;
      }
      return json({ ok: true, campaign });
    }
    if (action === "send_campaign") {
      const campaignId = String(body.campaign_id || "");
      const { data: campaign, error: ce } = await admin.from("whatsapp_campaigns").select("*").eq("id",campaignId).single();
      if (ce || !campaign) throw new Error("Campaign not found");
      if (campaign.status !== "queued" && campaign.status !== "completed_with_errors" && campaign.status !== "failed") throw new Error("Campaign is not ready to send");
      const stillApproved = await metaTemplates();
      if (!stillApproved.some((t: any) => t.name === campaign.template_name && t.language === campaign.template_language)) throw new Error("Template is no longer APPROVED or is not supported for sending");
      const { data: recs, error: re } = await admin.from("whatsapp_campaign_recipients").select("*").eq("campaign_id",campaignId).in("status",["pending","failed"]).limit(25);
      if (re) throw re;
      if (!recs?.length) throw new Error("No pending recipients to send");
      const token = env("META_WHATSAPP_ACCESS_TOKEN");
      const phoneId = env("META_WHATSAPP_PHONE_NUMBER_ID");
      if (!token || !phoneId) throw new Error("Meta access token or Phone Number ID secret is missing");
      await admin.from("whatsapp_campaigns").update({ status:"sending", started_at: campaign.started_at || new Date().toISOString() }).eq("id",campaignId);
      let sentNow = 0;
      for (const recipient of recs) {
        const [{ data: pref }, { data: currentShop }] = await Promise.all([
          admin.from("whatsapp_shop_preferences").select("consent_status,phone_e164").eq("shop_id",recipient.shop_id).maybeSingle(),
          admin.from("shops").select("phone").eq("id",recipient.shop_id).maybeSingle()
        ]);
        const currentPhone = e164(currentShop?.phone || "");
        if (currentPhone && currentPhone !== pref?.phone_e164) {
          await admin.from("whatsapp_shop_preferences").update({
            phone_e164: currentPhone, consent_status: "unknown", consent_source: "phone_changed_reconsent_required",
            consent_evidence: null, consent_recorded_at: null, opted_out_at: null, updated_at: new Date().toISOString()
          }).eq("shop_id",recipient.shop_id);
        }
        if (!pref || pref.consent_status !== "opted_in" || pref.phone_e164 !== recipient.phone_e164 || currentPhone !== recipient.phone_e164) {
          await admin.from("whatsapp_campaign_recipients").update({ status:"opted_out", error_message:"Suppressed: current consent is not opted in", updated_at:new Date().toISOString() }).eq("id",recipient.id);
          continue;
        }
        const { data: claimed } = await admin.from("whatsapp_campaign_recipients").update({ status:"sending", updated_at:new Date().toISOString() }).eq("id",recipient.id).eq("status",recipient.status).select("id");
        if (!claimed?.length) continue;
        const payload = {
          messaging_product:"whatsapp", recipient_type:"individual", to:digits(recipient.phone_e164), type:"template",
          template:{ name:campaign.template_name, language:{ code:campaign.template_language },
            ...(recipient.template_parameters?.length ? { components:[{ type:"body", parameters:recipient.template_parameters.map((text: string)=>({type:"text",text})) }] } : {}) }
        };
        try {
          const response = await fetch(graphBase()+"/"+encodeURIComponent(phoneId)+"/messages",{method:"POST",headers:metaHeaders(),body:JSON.stringify(payload)});
          const result = await response.json();
          if (!response.ok) {
            await admin.from("whatsapp_campaign_recipients").update({ status:"failed",error_code:String(result?.error?.code || "META_ERROR"),error_message:String(result?.error?.message || "Meta send failed").slice(0,500),updated_at:new Date().toISOString() }).eq("id",recipient.id);
          } else {
            await admin.from("whatsapp_campaign_recipients").update({ status:"sent",meta_message_id:result?.messages?.[0]?.id || null,sent_at:new Date().toISOString(),error_code:null,error_message:null,updated_at:new Date().toISOString() }).eq("id",recipient.id).eq("status","sending");
            sentNow++;
          }
        } catch (err) {
          await admin.from("whatsapp_campaign_recipients").update({ status:"failed",error_code:"NETWORK_ERROR",error_message:String(err).slice(0,500),updated_at:new Date().toISOString() }).eq("id",recipient.id);
        }
      }
      await updateCampaignCounts(admin,campaignId);
      return json({ ok:true, sent_now:sentNow, processed:recs.length });
    }
    if (action === "campaign_detail") {
      const id = String(body.campaign_id || "");
      const [{ data: campaign, error: ce }, { data: recipients, error: re }] = await Promise.all([
        admin.from("whatsapp_campaigns").select("*").eq("id",id).single(),
        admin.from("whatsapp_campaign_recipients").select("*").eq("campaign_id",id).order("shop_name")
      ]);
      if (ce) throw ce; if (re) throw re;
      return json({ campaign, recipients: recipients || [] });
    }
    throw new Error("Unknown action");
  } catch (err) {
    return json({ error: String((err as any)?.message || err) }, 400);
  }
});
