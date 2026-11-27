# KepToh POS V2 — Infrastructure, Accounts & Deployment Runbook

> **อัปเดตล่าสุด:** 27 พฤศจิกายน 2026 (`origin/main` @ `071e89a`)  
> **หมายเหตุด้านความปลอดภัย:** เอกสารนี้เก็บเฉพาะชื่อบัญชี, Project ID, ลิงก์ Dashboard, โดเมน, และคำสั่ง Deploy **ไม่มีการเก็บ Secret Key, Password, Service Role Key หรือ Token ใดๆ** — ให้ดูค่าความลับจาก Dashboard ของแต่ละผู้ให้บริการโดยตรง

---

## 1. ผังภาพรวมระบบ (Production Architecture)

```mermaid
flowchart LR
  User["ลูกค้า / เจ้าของร้าน"]
  Site["keptoh.com / www.keptoh.com\n(Cloudflare Pages: keptoh)\nAstro V2.1 (TH/EN/ZH)"]
  Pos["pos.keptoh.com\n(Vercel: keptohpos-v2-prototype)\nFlutter Web + Offline Drift/SW"]
  DNS["Cloudflare DNS\nkeptoh.com"]
  Turnstile["Cloudflare Turnstile\nWidget: KepToh POS"]
  Supa["Supabase PostgreSQL 17\npbujdexhdzglymgnbsuw\n(ap-southeast-2)\nAuth · RLS · 36 Migrations · Realtime"]
  OAuth["LINE Login (OIDC)\nGoogle OAuth (keptoh-pos)"]

  User -->|เข้าเว็บการตลาด| DNS --> Site
  Site -->|CTA ทดลองใช้ฟรี| Pos
  User -->|ใช้งาน POS| DNS -->|CNAME DNS-only| Pos
  Pos -->|Bot Check| Turnstile
  Pos -->|REST / RPC / Realtime| Supa
  Pos -->|Owner Login| OAuth --> Supa
```

---

## 2. สารบัญบริการและบัญชีทั้งหมด (Services & Accounts Directory)

| บริการ | หน้าที่ | บัญชี / Org | Project / ID | URL / Dashboard |
| :--- | :--- | :--- | :--- | :--- |
| **GitHub** | Source Code & CI | `bosocmputer` | `KepTohPOS-V2` (branch หลัก: `main`) | https://github.com/bosocmputer/KepTohPOS-V2 |
| **Vercel** | Hosting ตัวแอป POS (`app/`) | `boscatdog-6895` (`boscatdog-6895s-projects`) | `keptohpos-v2-prototype` | https://vercel.com/boscatdog-6895s-projects/keptohpos-v2-prototype |
| **Supabase** | Database, Auth, RLS, Realtime | `bosocmputer's Org` (`dmqlianvndebejazojxr`) | `KepTohPOS-V2` · Ref: `pbujdexhdzglymgnbsuw` (`ap-southeast-2`) | https://supabase.com/dashboard/project/pbujdexhdzglymgnbsuw |
| **Cloudflare (DNS)** | จัดการโดเมน `keptoh.com` | `Bos_catdog@hotmail.com` (`6e739bd14cf078941130f6f56b0657ca`) | Zone: `keptoh.com` | https://dash.cloudflare.com/6e739bd14cf078941130f6f56b0657ca/keptoh.com/dns/records |
| **Cloudflare Pages** | Hosting เว็บการตลาด (`site/`) | `Bos_catdog@hotmail.com` (`6e739bd14cf078941130f6f56b0657ca`) | Project: `keptoh` (**ไม่ได้ผูก Git** — Deploy ผ่าน Wrangler) | https://dash.cloudflare.com/6e739bd14cf078941130f6f56b0657ca/pages/view/keptoh |
| **Cloudflare Turnstile** | กันบอทหน้า Login / ผูกเครื่อง | `Bos_catdog@hotmail.com` (`6e739bd14cf078941130f6f56b0657ca`) | Widget: `KepToh POS` (Site Key: `0x4AAAAAAF4TLVhNbedHKhbl`, Managed) | https://dash.cloudflare.com/6e739bd14cf078941130f6f56b0657ca/turnstile |
| **Google Cloud** | Google OAuth สำหรับเจ้าของร้าน | `bosnontawat.ai@gmail.com` | Project: `KepToh POS` (`keptoh-pos`) · Status: **In production** | https://console.cloud.google.com/auth/overview?project=keptoh-pos |
| **LINE Developers** | LINE Login (OIDC) + OA ติดต่อ | บัญชี LINE Developers ของเจ้าของระบบ | OA: `@428wicvw` · ผูกเป็น `custom:line` ใน Supabase | https://developers.line.biz/console/ |

---

## 3. รายละเอียดการตั้งค่าแต่ละจุด (Configuration Map)

### 3.1 โดเมนและ DNS (`keptoh.com` บน Cloudflare DNS)

| Type | Name | Target / Content | Proxy Status | หมายเหตุ |
| :--- | :--- | :--- | :--- | :--- |
| `CNAME` | `keptoh.com` | `keptoh.pages.dev` | **Proxied** (เมฆส้ม) | เว็บการตลาด Astro หลัก |
| `CNAME` | `www` | `keptoh.pages.dev` | **Proxied** (เมฆส้ม) | เว็บการตลาด `www.keptoh.com` |
| `CNAME` | `pos` | `2605e51fa581044a.vercel-dns-017.com` | **DNS only** (เมฆเทา) | **สำคัญ:** ต้องปิด Proxy เพื่อให้ Vercel ออกและต่ออายุ SSL ให้ `pos.keptoh.com` ได้ |

### 3.2 Vercel (`keptohpos-v2-prototype`)
- **โดเมนที่ผูกอยู่ (Environment: Production):**
  - `https://pos.keptoh.com` *(โดเมน Production หลัก)*
  - `https://keptoh-staging.vercel.app`
  - `https://keptohpos-v2-prototype.vercel.app`
- **Build Pipeline:** กำหนดใน `vercel.json` → รัน `bash scripts/vercel-build.sh` → output `app/build/web` (รวมสร้าง Service Worker สำหรับ Offline)
- **Environment Variables ที่ตั้งไว้ (Production & Preview):**
  - `POS_BACKEND` (`supabase`)
  - `SUPABASE_URL` (`https://pbujdexhdzglymgnbsuw.supabase.co`)
  - `SUPABASE_ANON_KEY` *(Secret ใน Vercel Dashboard)*
  - `CAPTCHA_SITE_KEY` (`0x4AAAAAAF4TLVhNbedHKhbl`)
- **การ Deploy:** Auto-deploy ทุกครั้งที่ push ขึ้น `origin/main` (ใช้เวลา build ~3 นาที)

### 3.3 Supabase (`pbujdexhdzglymgnbsuw`)
- **Database:** PostgreSQL 17 · มี `supabase/migrations/` รวม **36 ไฟล์** (ล่าสุด `20261127000300_stock_modes_and_bom.sql`)
- **Realtime Settings:**
  - `Enable Realtime service` = **ON**
  - `Allow public access to channels` = **OFF** *(บังคับ private channels ผ่าน RLS `can_read_shop`)*
- **Authentication ➔ URL Configuration:**
  - **Site URL:** `https://pos.keptoh.com`
  - **Redirect URLs:** `https://pos.keptoh.com/**`, `https://keptoh-staging.vercel.app/**`, `http://localhost:3000/**`
- **Authentication ➔ Attack Protection:**
  - `Enable Captcha protection` = **ON** (`Turnstile by Cloudflare`, ผูก Secret Key ของ Widget `KepToh POS`)

### 3.4 Google Cloud OAuth (`keptoh-pos`)
- **Branding:**
  - Application home page: `https://keptoh.com`
  - Application privacy policy link: `https://keptoh.com/privacy`
  - Authorized domains: `keptoh.com`, `pbujdexhdzglymgnbsuw.supabase.co`
- **Audience:** Publishing status = **`In production`** (`User type: External`)
- **OAuth 2.0 Client (`Web client 1`):**
  - Client ID (public): `870891373725-9c6mjb6gvjp1t3ed0hm6u8mfsov9ood4.apps.googleusercontent.com`
  - Authorized JavaScript origins: `https://pos.keptoh.com`
  - Authorized redirect URIs: `https://pbujdexhdzglymgnbsuw.supabase.co/auth/v1/callback`

### 3.5 Cloudflare Pages (`site/` — Astro V2.1)
- **ไฟล์ตั้งค่าหลัก:**
  - `site/astro.config.mjs` (`SITE_URL = 'https://keptoh.com'`)
  - `site/src/config.ts` (`SITE_URL = 'https://keptoh.com'`, `APP_URL = 'https://pos.keptoh.com'`)
  - `site/public/robots.txt` (`Sitemap: https://keptoh.com/sitemap-index.xml`)
  - `site/public/og/{th,en,zh}.png` (`1200×630` Open Graph images ครบ 3 ภาษา)
  - `site/public/shots/*.webp` (ภาพหน้าจอ V2 จริงทั้งขนาด 1280px และ 800px)

---

## 4. คู่มือคำสั่ง Deploy (Step-by-Step Runbook)

### 4.1 Deploy Database Migrations (ทำก่อน Merge โค้ดที่ใช้ Schema/RPC ใหม่เสมอ!)

```bash
cd /Users/nontawatwongnuk/dev_bos/KepTohPOS-V2

# 1) ตรวจว่าเครื่อง link อยู่กับโปรเจกต์ pbujdexhdzglymgnbsuw และดู diff migration
supabase migration list

# 2) รันทดสอบ SQL + pgTAP ในเครื่องก่อน (ถ้าเปิด Docker)
supabase test db

# 3) Push migration ขึ้น Production (pbujdexhdzglymgnbsuw)
supabase db push
```

### 4.2 Deploy ตัวแอป POS (`app/` → `https://pos.keptoh.com`)

Vercel ผูก Auto-deploy กับกิ่ง `main` บน GitHub อยู่แล้ว:

```bash
cd /Users/nontawatwongnuk/dev_bos/KepTohPOS-V2

# 1) รันตรวจวิเคราะห์และเทสต์ก่อน merge
cd app && flutter analyze && flutter test && cd ..

# 2) Merge กิ่งฟีเจอร์เข้า main แล้ว push
git fetch . refs/heads/<feature-branch>:refs/heads/main
git push origin main

# 3) เช็กสถานะ Vercel build (ปกติใช้เวลา ~3 นาที)
cd app && vercel ls | head -n 6
```

### 4.3 Deploy เว็บไซต์การตลาด (`site/` → `https://keptoh.com`)

> **หมายเหตุสำคัญ:** Cloudflare Pages โปรเจกต์ `keptoh` **ไม่ได้ผูก GitHub Auto-deploy** — ทุกครั้งที่แก้ไฟล์ใน `site/` ต้องรัน `wrangler pages deploy` เองด้วย!

```bash
cd /Users/nontawatwongnuk/dev_bos/KepTohPOS-V2/site

# 1) ตรวจ login Cloudflare Wrangler (บัญชี Bos_catdog@hotmail.com)
npx wrangler whoami

# 2) Build Astro static site (ออกที่ site/dist/)
npm run build

# 3) Deploy ขึ้น Cloudflare Pages (keptoh.com, www.keptoh.com, keptoh.pages.dev)
npx wrangler pages deploy dist --project-name keptoh --branch main
```

---

## 5. เช็กลิสต์เมื่อเพิ่ม/เปลี่ยนโดเมน หรือแก้ปัญหาที่พบบ่อย

### หากในอนาคตต้องการเพิ่มหรือเปลี่ยนโดเมนของตัวแอป POS ต้องแก้ครบ 5 จุด:
1. **Vercel Domains:** `vercel domains add <new-domain> keptohpos-v2-prototype` แล้วรัน `vercel domains verify <new-domain>` เพื่อรับค่า CNAME
2. **Cloudflare DNS:** เพิ่ม `CNAME` ตามค่าที่ Vercel ให้ โดยตั้ง Proxy เป็น **DNS only (เมฆเทา)**
3. **Supabase Auth (`URL Configuration`):** อัปเดต `Site URL` และเพิ่ม `https://<new-domain>/**` ใน `Redirect URLs`
4. **Cloudflare Turnstile:** เพิ่ม `<new-domain>` ใน **Hostname Management** ของ Widget `KepToh POS` (`0x4AAAAAAF4TLVhNbedHKhbl`)
5. **Google Cloud OAuth (`Web client 1`):** เพิ่ม `https://<new-domain>` ใน **Authorized JavaScript origins** (และแก้ `APP_URL` ใน `site/src/config.ts` แล้ว redeploy `site/`)

### ปัญหาที่อาจเจอและวิธีแก้เร็ว:
- **ล็อกอินหน้า `pos.keptoh.com` ติด Turnstile error:** ตรวจว่าโดเมนนั้นอยู่ใน Hostname Management ของ Widget `KepToh POS` (`0x4AAAAAAF4TLVhNbedHKhbl`) และตรงกับ `CAPTCHA_SITE_KEY` บน Vercel
- **รูปบน `keptoh.com` ยังเห็นรูปเก่าหลัง Deploy:** Cloudflare Pages ตั้ง `cache-control: max-age=14400` (4 ชม.) — ให้กด Hard Reload (`Cmd+Shift+R`) เพื่อล้าง browser cache
- **ต้องการซ่อนร้านทดสอบ (Archive Shop):** ใช้ฟังก์ชัน `public.archive_shop(p_shop_id)` ในแอป (ปิดกะ/โต๊ะก่อน) ซึ่งจะตั้ง `archived_at = now()`, ลบ `private.device_pairings`, และเพิกถอน `public.devices` โดยไม่ทำลายประวัติการขาย
- **GitHub Actions CI (`Browser end-to-end tests` แดง):** ปัจจุบัน `Flutter analyze and tests`, `pgTAP`, `supabase db lint`, และ `flutter test test/integration` ผ่านทั้งหมด แต่ `app/integration_test/support.dart` ยังอ้างอิงหน้า email login เก่า (`owner-email-input`) เป็น backlog แยกไม่กระทบแอป Production
