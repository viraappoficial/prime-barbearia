// Edge Function link-senha: um ADMIN logado pede { email, chat_id, nome? } e a pessoa recebe, pelo WhatsApp, um link de uso único
// que só deixa trocar a senha DELA (link de recuperação do próprio Supabase Auth, gerado para aquele e-mail).
// Deploy COM verificação de JWT. O link não é devolvido para a tela: vai direto na conversa da pessoa.
import { createClient } from "npm:@supabase/supabase-js@2";

const ORIGENS = ["https://primebarbearia.app.br", "https://www.primebarbearia.app.br", "https://staff.primebarbearia.app.br"];
const cors = (req: Request) => ({
  "Access-Control-Allow-Origin": ORIGENS.includes(req.headers.get("origin") ?? "") ? req.headers.get("origin")! : ORIGENS[0],
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Vary": "Origin",
});
const URL_BANCO = Deno.env.get("SUPABASE_URL")!;
const admin = createClient(URL_BANCO, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const resp = (req: Request, status: number, corpo: unknown) => new Response(JSON.stringify(corpo), { status, headers: { ...cors(req), "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(req) });
  if (req.method !== "POST") return resp(req, 405, { ok: false, erro: "método" });
  try {
    // quem chama: precisa estar logado e ser ADMIN da equipe
    const token = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "");
    const { data: u } = await admin.auth.getUser(token);
    const emailQuemPede = u?.user?.email?.toLowerCase();
    if (!emailQuemPede) return resp(req, 401, { ok: false, erro: "faça login" });
    const { data: eq } = await admin.from("barbers").select("role").ilike("email", emailQuemPede).maybeSingle();
    if (!eq || eq.role !== "admin") return resp(req, 403, { ok: false, erro: "só administrador" });

    const corpo = await req.json().catch(() => ({}));
    const email = String(corpo.email ?? "").trim().toLowerCase();
    const chat = String(corpo.chat_id ?? "").trim();
    const nome = String(corpo.nome ?? "").trim().split(/\s+/)[0].slice(0, 30);
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return resp(req, 400, { ok: false, erro: "e-mail inválido" });
    if (!/^\d{10,15}@c\.us$/.test(chat)) return resp(req, 400, { ok: false, erro: "chat_id inválido (ex.: 5514999999999@c.us)" });

    // o link é do e-mail pedido e só serve para trocar a senha daquela conta
    const { data, error } = await admin.auth.admin.generateLink({ type: "recovery", email, options: { redirectTo: "https://www.primebarbearia.app.br/" } });
    const link = data?.properties?.action_link;
    if (error || !link) return resp(req, 404, { ok: false, erro: "não achei conta com esse e-mail" });

    const texto = `${nome ? nome + ", aqui" : "Aqui"} é o Léo, da Prime 💈\n\nSegue o link pra você criar uma senha nova:\n${link}\n\nÉ só tocar, escolher a senha e salvar. O link vale uma vez só e é só seu. Se der qualquer problema, me avisa por aqui.`;
    const { error: e2 } = await admin.from("whatsapp_messages").insert({ chat_id: chat, contact_phone: chat.replace(/@c\.us$/, ""), direction: "outbound", status: "pending", body: texto });
    if (e2) return resp(req, 500, { ok: false, erro: "não consegui colocar na fila do WhatsApp" });
    return resp(req, 200, { ok: true, enviado_para: chat });
  } catch (e) {
    console.error("link-senha", e);
    return resp(req, 500, { ok: false, erro: "falhou" });
  }
});
