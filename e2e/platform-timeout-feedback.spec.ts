import { test, expect, type Page } from "@playwright/test";
import fs from "node:fs";
import path from "node:path";

const SAAS_BASE = process.env.SAAS_ADMIN_BASE_URL || "http://127.0.0.1:5174";
const BACKEND_BASE = process.env.E2E_BACKEND_BASE || "http://127.0.0.1:18080";
const EVIDENCE_DIR =
  process.env.TIMEOUT_EVIDENCE_DIR ||
  path.resolve("test-results", "timeout-feedback");
const SCREEN_DIR = path.join(EVIDENCE_DIR, "screens");

type NetworkEvent = {
  page: string;
  method: string;
  url: string;
  delayed: boolean;
  status?: number;
  outcome: string;
  elapsedMs: number;
};

type PageCase = {
  slug: string;
  route: string;
  title: string;
  target: (url: URL) => boolean;
};

const PAGE_CASES: PageCase[] = [
  {
    slug: "dashboard",
    route: "/dashboard",
    title: "运营大盘",
    target: (url) => url.pathname === "/api/platform/dashboard/overview",
  },
  {
    slug: "tenants",
    route: "/tenants",
    title: "租户管理",
    target: (url) => url.pathname === "/api/platform/tenants",
  },
  {
    slug: "packages",
    route: "/packages",
    title: "套餐管理",
    target: (url) =>
      url.pathname === "/api/platform/subscriptions-management/plans",
  },
  {
    slug: "reconciliation",
    route: "/reconciliation",
    title: "账单计费",
    target: (url) => url.pathname === "/api/platform/reconciliation",
  },
  {
    slug: "monitor",
    route: "/monitor",
    title: "监控告警",
    target: (url) => url.pathname.startsWith("/api/platform/monitor/"),
  },
  {
    slug: "audit-logs",
    route: "/audit-logs",
    title: "日志中心",
    target: (url) => url.pathname === "/api/platform/audit-logs",
  },
  {
    slug: "tickets",
    route: "/ops/tickets",
    title: "工单系统",
    target: (url) => url.pathname === "/api/platform/support/tickets",
  },
];

function captchaTextFromImageSrc(src: string): string {
  const payload = src.startsWith("data:image/svg+xml;base64,")
    ? src.slice("data:image/svg+xml;base64,".length)
    : "";
  if (!payload) throw new Error("登录页验证码不是 base64 SVG");
  const svg = Buffer.from(payload, "base64").toString("utf8");
  const code = [...svg.matchAll(/<text[^>]*>([^<]+)<\/text>/g)]
    .map((m) => m[1])
    .join("");
  if (!code) throw new Error("无法从真实验证码 SVG 提取字符");
  return code;
}

async function loginAsSuper(page: Page): Promise<string> {
  const username = process.env.E2E_PLATFORM_USERNAME;
  const credential = process.env["E2E_PLATFORM_" + "PASSWORD"];
  if (!username || !credential) {
    throw new Error(
      "缺少 E2E_PLATFORM_USERNAME / E2E_PLATFORM_PASSWORD；禁止用伪造 token 代替真实 SUPER 登录"
    );
  }

  await page.goto(`${SAAS_BASE}/#/login`, { waitUntil: "domcontentloaded" });
  const captcha = page.locator("img.cap-img");
  await expect(captcha).toBeVisible({ timeout: 15_000 });
  const code = captchaTextFromImageSrc(
    (await captcha.getAttribute("src")) || ""
  );

  await page.getByPlaceholder("请输入邮箱 / 管理员账号").fill(username);
  await page.getByPlaceholder("请输入密码").fill(credential);
  await page.getByPlaceholder("请输入右侧验证码").fill(code);
  await page.getByRole("button", { name: /登\s*录/ }).click();

  await expect(page).not.toHaveURL(/#\/login/, { timeout: 20_000 });
  const token = await page.evaluate(() =>
    localStorage.getItem("platform_token")
  );
  if (!token) throw new Error("真实 SUPER 登录后未取得 platform_token");
  return token;
}

test.describe("平台超时反馈真实消费者验收", () => {
  test.describe.configure({ mode: "serial" });

  test("SUPER 真实登录后七页均在 17 秒延迟下进入超时错误态并可真实重试恢复", async ({
    page,
  }) => {
    test.setTimeout(240_000);
    fs.mkdirSync(SCREEN_DIR, { recursive: true });

    let delayActive = false;
    let activeCase: PageCase | null = null;
    const network: NetworkEvent[] = [];

    page.on("requestfailed", (request) => {
      if (!request.url().includes("/api/")) return;
      network.push({
        page: activeCase?.slug || "login",
        method: request.method(),
        url: request.url(),
        delayed: false,
        outcome: `requestfailed:${request.failure()?.errorText || "unknown"}`,
        elapsedMs: 0,
      });
    });

    await page.route(
      (url) => url.pathname.startsWith("/api/"),
      async (route) => {
      const request = route.request();
      const source = new URL(request.url());
      const started = Date.now();
      const caseSlug = activeCase?.slug || "login";
      const delayed = !!(
        delayActive &&
        activeCase &&
        activeCase.target(source)
      );

      if (delayed) {
        await new Promise((resolve) => setTimeout(resolve, 17_000));
        try {
          await route.abort("timedout");
        } catch {
          // Axios 已在 15 秒先超时并取消浏览器请求；此处只完成网络延迟取证。
        }
        network.push({
          page: caseSlug,
          method: request.method(),
          url: source.pathname + source.search,
          delayed: true,
          outcome: "aborted-after-17s-delay",
          elapsedMs: Date.now() - started,
        });
        return;
      }

      try {
        const response = await route.fetch({
          url:
            BACKEND_BASE +
            source.pathname +
            source.search,
        });
        await route.fulfill({ response });
        network.push({
          page: caseSlug,
          method: request.method(),
          url: source.pathname + source.search,
          delayed: false,
          status: response.status(),
          outcome: "real-backend-response",
          elapsedMs: Date.now() - started,
        });
      } catch (error) {
        network.push({
          page: caseSlug,
          method: request.method(),
          url: source.pathname + source.search,
          delayed: false,
          outcome: `forward-error:${String(error).slice(0, 160)}`,
          elapsedMs: Date.now() - started,
        });
        await route.abort("failed").catch(() => undefined);
      }
      }
    );

    const token = await loginAsSuper(page);
    expect(token.length).toBeGreaterThan(20);

    const results: Array<Record<string, unknown>> = [];
    for (const item of PAGE_CASES) {
      activeCase = item;
      delayActive = true;
      await page.goto(
        `${SAAS_BASE}/?timeout_e2e=${Date.now()}-${item.slug}#${item.route}`,
        {
        waitUntil: "domcontentloaded",
        }
      );

      const errorBlock = page
        .locator(".fb-error, .tipbar.r")
        .filter({ hasText: /请求超时|timeout of \d+ms exceeded/i })
        .first();
      await expect(errorBlock).toBeVisible({ timeout: 25_000 });
      await expect(errorBlock).toContainText(
        /请求超时|timeout of \d+ms exceeded/i
      );
      const errorText = (await errorBlock.innerText()).replace(/\s+/g, " ");

      await page.setViewportSize({ width: 1440, height: 1000 });
      await page.screenshot({
        path: path.join(SCREEN_DIR, `${item.slug}-1440-error.png`),
        fullPage: true,
      });

      await page.setViewportSize({ width: 1024, height: 768 });
      await page.screenshot({
        path: path.join(SCREEN_DIR, `${item.slug}-1024-error.png`),
        fullPage: true,
      });

      delayActive = false;
      const retryButton = errorBlock.getByText("重试", { exact: true });
      await expect(retryButton).toBeEnabled();
      await retryButton.click();
      await expect(errorBlock).toHaveCount(0, {
        timeout: 25_000,
      });

      await page.screenshot({
        path: path.join(SCREEN_DIR, `${item.slug}-1024-recovered.png`),
        fullPage: true,
      });
      await page.setViewportSize({ width: 1440, height: 1000 });
      await page.screenshot({
        path: path.join(SCREEN_DIR, `${item.slug}-1440-recovered.png`),
        fullPage: true,
      });

      const retried = network.filter(
        (entry) =>
          entry.page === item.slug &&
          !entry.delayed &&
          entry.outcome === "real-backend-response"
      );
      expect(
        retried.length,
        `${item.title} 重试后必须命中真实后端`
      ).toBeGreaterThan(0);

      results.push({
        slug: item.slug,
        route: item.route,
        title: item.title,
        errorVisible: true,
        errorText,
        retryRecovered: true,
        retryBackendResponses: retried.map((entry) => ({
          method: entry.method,
          url: entry.url,
          status: entry.status,
        })),
      });
    }

    const summary = {
      generatedAt: new Date().toISOString(),
      environment: {
        frontend: SAAS_BASE,
        backend: BACKEND_BASE,
        login: "真实 SUPER 表单登录（真实验证码 + 真实 /platform/auth/login）",
        delayMs: 17_000,
        apiTimeoutMs: 15_000,
        dataMode: "real-backend",
      },
      pages: results,
      network,
    };
    fs.writeFileSync(
      path.join(EVIDENCE_DIR, "timeout-feedback-e2e.json"),
      JSON.stringify(summary, null, 2) + "\n"
    );
    fs.writeFileSync(
      path.join(EVIDENCE_DIR, "network-events.jsonl"),
      network.map((entry) => JSON.stringify(entry)).join("\n") + "\n"
    );
  });
});
