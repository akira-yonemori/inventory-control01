const BASE = "http://app.invalid";

/**
 * ログイン後の行き先を、このサイトの中だけに限る。外に出る物は "/" にする。
 *
 * 文字の先頭だけで見分けると、「/（タブ）/外のサイト」のような書き方がすり抜ける
 * （ブラウザがタブや改行を取り除いて読むため）。ブラウザと同じ読み方をしてから比べる。
 */
export function safeNextPath(next: string | null | undefined): string {
  if (!next || !next.startsWith("/")) return "/";
  try {
    const url = new URL(next, BASE);
    if (url.origin !== BASE || url.pathname.startsWith("//")) return "/";
    return url.pathname + url.search + url.hash;
  } catch {
    return "/";
  }
}
