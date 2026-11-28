# ลบบัญชีและเปิดแอปใหม่บน Android API 35

ทดสอบวันที่ 28 พฤศจิกายน 2026 บน `LexiQuest_MediaReview_API35`
โปรไฟล์ทดสอบ 11 ใช้ Debug APK versionCode 54 เปิด Cloud Sync และ Account
Deletion ด้วย Firebase Auth และ Firestore Emulator ใน
`demo-lexiquest-pre-beta` ตัวปรับเชื่อม FastAPI สำหรับทดสอบอนุญาตให้ลบได้
เฉพาะบัญชีสังเคราะห์ A [ผลตรวจและ SHA-256](evidence.json)

| กรณี | สิ่งที่ตรวจได้ |
| --- | --- |
| ติดตั้ง v54 ทับสถานะค้างจาก v53 | แอปกลับหน้าเข้าสู่ระบบ ล้างผู้ใช้ที่ค้างใน Firebase Auth cache และล้าง UID เดิมใน Drift โดยเก็บ owner ผู้เยี่ยมชมเดิม [ภาพจาก Android](v53-upgrade-signed-out.png) |
| ลบบัญชี A และเปิดแอปใหม่ | สร้างชุดคำและคำศัพท์อย่างละหนึ่งรายการและได้รับการยืนยันจาก Firestore บันทึกสำเนา JSON ผ่าน Android แล้วลบจาก Settings. FastAPI ตอบ HTTP 200. หลังปิดโปรเซสแล้วเปิดใหม่ แอปอยู่หน้าเข้าสู่ระบบ ไม่มีผู้ใช้ค้างใน Firebase Auth cache และ Drift มี UID เดิม 0 แถว [ภาพจาก Android](deletion-and-cold-restart.png) |
| เปิดแอปใหม่ออฟไลน์ | Android ไม่มีเครือข่ายหลัก แอปอยู่หน้าเข้าสู่ระบบ Auth cache ว่าง และ owner ผู้เยี่ยมชมไม่มี Firebase UID [ภาพจาก Android](offline-restart-signed-out.png) |
| ตรวจข้อมูลหลังลบ | SQLite v27 ให้ `quick_check = ok` ตรวจ 32 ตารางที่มี `owner_id` แล้วไม่พบข้อมูลของ owner ที่ลบ. Firebase Auth ตอบ `EMAIL_NOT_FOUND` สำหรับ A และ Firestore เหลือเอกสารของ A 0 รายการ. บัญชี B ยังลงชื่อเข้าใช้ได้และเอกสารควบคุมยังอยู่ |

## ที่มาของ APK และโค้ด

APK ที่จับภาพสร้างจาก workspace บน `main` ที่มีฐาน
`1ac08c848d9b0f86ed8802ceacaf25dbdb9a4e48` ก่อนแยก commit
ตรวจ SHA-256 ของไฟล์ APK ตรงกับไฟล์ที่ติดตั้งบน Android API 35
และเทียบซอร์ส Dart ของ runtime ที่แก้กับซอร์สใน APK ทดสอบแล้ว
ใช้ `app_bootstrap.dart` จาก APK v53 ใน commit พื้นฐาน `f3f8d62a`
เพื่อแยกการต่อบริการเดิมออกจากการแก้ล้างเซสชันใน v54
ผลบนอีมูเลเตอร์ครอบคลุมบัญชีสังเคราะห์
สถานะ staging และการอนุมัติ Beta อยู่ใน [Pre-Beta Checklist](../../pre-beta-readiness.md)

Flutter ชุดเต็มของ workspace ที่สร้าง APK ผ่าน 2,559 เทสต์ และ Backend
Auth กับ Account Deletion ผ่าน 80 เทสต์ ตรวจซ้ำก่อน commit ด้วย Flutter
117 เทสต์ที่ครอบคลุมการลบ การคืนเซสชัน และการเริ่มแอป พร้อม
`flutter analyze --no-pub` ซึ่งไม่พบปัญหา
