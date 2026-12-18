// Función «crear-usuario» – Sistema de Mapeo Geográfico de Encamados (INSESO)
// Crea cuentas (técnico o supervisor) y cambia contraseñas. Solo la pueden usar supervisores activos.
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const resp = (cuerpo: unknown, estado = 200) =>
  new Response(JSON.stringify(cuerpo), { status: estado, headers: { ...CORS, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return resp({ error: "Método no permitido" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
    const servicio = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

    // 1) ¿Quién llama? Debe ser un supervisor activo
    const auth = req.headers.get("Authorization") ?? "";
    const cliente = createClient(url, anon, { global: { headers: { Authorization: auth } } });
    const { data: u, error: eU } = await cliente.auth.getUser();
    if (eU || !u?.user) return resp({ error: "Sesión no válida. Vuelva a entrar en el panel." }, 401);
    const admin = createClient(url, servicio, { auth: { persistSession: false } });
    const { data: yo } = await admin.from("perfiles").select("rol, activo").eq("id", u.user.id).maybeSingle();
    if (!yo || yo.rol !== "supervisor" || !yo.activo) return resp({ error: "Solo un supervisor activo puede gestionar cuentas." }, 403);

    const b = await req.json();
    // 2) Crear cuenta
    if (b.accion === "crear") {
      const nombre = String(b.nombre ?? "").trim();
      const email = String(b.email ?? "").trim().toLowerCase();
      const clave = String(b.clave ?? "");
      const rol = b.rol === "supervisor" ? "supervisor" : "tecnico";
      if (!nombre || !email) return resp({ error: "Faltan el nombre o el correo." }, 400);
      if (clave.length < 8) return resp({ error: "La contraseña debe tener al menos 8 caracteres." }, 400);
      const { data: nuevo, error } = await admin.auth.admin.createUser({
        email, password: clave, email_confirm: true, user_metadata: { nombre },
      });
      if (error) {
        const ya = /already|registered|exists/i.test(error.message);
        return resp({ error: ya ? "Ya existe una cuenta con ese correo." : error.message }, 400);
      }
      const { error: eP } = await admin.from("perfiles")
        .upsert({ id: nuevo.user!.id, nombre, email, rol, activo: true }, { onConflict: "id" });
      if (eP) return resp({ error: "Cuenta creada, pero no se pudo guardar el perfil: " + eP.message }, 500);
      return resp({ ok: true, id: nuevo.user!.id });
    }
    // 3) Cambiar contraseña
    if (b.accion === "clave") {
      const clave = String(b.clave ?? "");
      if (!b.id) return resp({ error: "Falta la cuenta." }, 400);
      if (clave.length < 8) return resp({ error: "La contraseña debe tener al menos 8 caracteres." }, 400);
      const { error } = await admin.auth.admin.updateUserById(b.id, { password: clave });
      if (error) return resp({ error: error.message }, 400);
      return resp({ ok: true });
    }
    return resp({ error: "Acción no reconocida." }, 400);
  } catch (e) {
    return resp({ error: "Error interno: " + (e instanceof Error ? e.message : String(e)) }, 500);
  }
});
