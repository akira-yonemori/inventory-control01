import { AppMainColumn } from "@/components/layout/AppMainColumn";
import { AppShell } from "@/components/layout/AppShell";
import { createServerSupabaseClient } from "@/lib/supabase/server";
import { redirect } from "next/navigation";

export default async function AppLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const supabase = await createServerSupabaseClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  // 画面の案内だけ。守りの本体はデータベース側（20261226120000_restrict_roles.sql）。
  const { data: me } = await supabase
    .from("profiles")
    .select("role")
    .eq("id", user.id)
    .maybeSingle();
  const approved = me?.role === "admin" || me?.role === "user";

  return (
    <AppShell userEmail={user.email ?? null}>
      <AppMainColumn>
        {approved ? (
          children
        ) : (
          <p className="p-6 text-sm text-[var(--foreground)]">
            登録を受け付けました。管理者が承認すると使えるようになります。
          </p>
        )}
      </AppMainColumn>
    </AppShell>
  );
}
