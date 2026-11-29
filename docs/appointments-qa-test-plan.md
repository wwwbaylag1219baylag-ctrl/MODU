# НИЙТ.мн — цаг захиалгын QA / security test plan

> Төлөв: review checklist. Одоогоор Supabase дээр тест ажиллуулаагүй; төлбөртэй branch үүсгээгүй.

## Орчны хамгаалалт
- [ ] Зөвхөн тусдаа development/test database дээр турших.
- [ ] Production migration, production data, Auth тохиргоонд хүрэхгүй.
- [ ] Эхлээд migration draft дахь `businesses(id, owner_id, status)` таамгийг бодит schema-тай тулгах.
- [ ] RLS grants, admin helper, extension schema, migration naming conventions-ийг шалгах.

## Schema / integrity
- [ ] Үйлчилгээний duration 5–480 минутын гадна бол insert/update татгалзах.
- [ ] Үнэ сөрөг бол татгалзах.
- [ ] `starts_at >= ends_at` бол захиалга татгалзах.
- [ ] Нэг ажилтан, ижил хугацааны pending/confirmed захиалгууд давхцахад хоёр дахь нь constraint violation авах.
- [ ] Нэг ажилтны цагууд яг залгаа байвал зөвшөөрөх (`[start,end)`).
- [ ] Өмнөх захиалга cancelled болсон бол тухайн завсар дахин захиалах боломжтой.
- [ ] Өөр business-ийн service/staff ID-г холихыг composite foreign key хориглох.
- [ ] Working-hours break нь ажлын эхлэл/төгсгөлийн гадна байвал татгалзах.

## RLS isolation
- [ ] Anon нь public approved байгууллагын идэвхтэй catalog-ийг л унших.
- [ ] Pending/rejected байгууллагын үйлчилгээ, ажилтан, хуваарь anon-д харагдахгүй.
- [ ] Owner A нь Owner B-ийн service/staff/hours-ийг унших, бичих, өөрчлөх боломжгүй.
- [ ] Customer X нь Customer Y-ийн захиалгыг унших/өөрчлөх боломжгүй.
- [ ] Customer нь `customer_id`-г өөр хүний ID болгон insert хийхэд татгалзах.
- [ ] Anon захиалга insert/update/delete хийх боломжгүй.
- [ ] Owner нь өөр business-ийн захиалгыг унших/өөрчлөх боломжгүй.
- [ ] Update үед business/customer ownership солих оролдлого татгалзах.
- [ ] Admin access-ийг зөвхөн одоогийн `private.is_admin()` загварт нийцүүлэн тусад нь шалгах.

## Business workflow
- [ ] Байгууллага өөрийн үйлчилгээ, ажилтан, ажлын цаг үүсгэх/засах/идэвхгүй болгох.
- [ ] Боломжит цагийг үйлчилгээний duration, ажлын цаг, завсарлага, идэвхтэй захиалгатай тооцох.
- [ ] Байгууллага pending захиалгыг батлах эсвэл цуцлах.
- [ ] Customer зөвхөн өөрийн захиалгын төлөвийг харах.
- [ ] Цуцлагдсан цаг availability-д дахин гарч ирэх.

## Timezone / privacy
- [ ] Монгол байгууллагын цаг `Asia/Ulaanbaatar`-аар зөв харагдах.
- [ ] UTC хадгалалт болон local-time дүрслэл хооронд зөрүүгүй.
- [ ] DST ашигладаг timezone-д шилжилтийн өдрийн хуваарь зөв тооцогдох.
- [ ] Онош, өвчний түүх, регистр зэрэг эмзэг мэдээлэл захиалгын хүснэгтэд шаардагдахгүй.
- [ ] Log болон алдааны мессежид access token, хувийн мэдээлэл гарахгүй.

## Release gate
Production руу гаргахын өмнө migration review, RLS negative tests, double-book concurrency test,
Supabase Security Advisor, rollback plan болон хэрэглэгчийн баталгаажуулалтын шийдвэр бүгд шаардлагатай.

## Frontend regression checks (demo UI)
- [ ] Өнөөдрөөс өмнөх огноог сонгох боломжгүй.
- [ ] Өнөөдрийн өнгөрсөн цагууд disabled; ирээдүйн цаг сонгогдоно.
- [ ] Огноо солиход өмнөх цагийн сонголт арилж, боломжгүй цаг дахин идэвхжихгүй.
- [ ] Ажилтны нэрээр хайхад тохирох байгууллага гарч ирнэ.
- [ ] Байгууллагын ажлын дуусах цаг эхлэх цагаас өмнө эсвэл тэнцүү бол алдаа харуулна.
- [ ] Tab сонголтын aria-selected төлөв зөв шинэчлэгдэнэ.
- [ ] Харагдах focus төлөв, жижиг дэлгэцийн layout, reduced-motion тохиргоог шалгах.
- [ ] Demo баталгаажуулах товч бодит захиалга хадгалахгүй гэдгийг UI дээр тодорхой харуулах.

> 2026-11-29: Frontend demo-ийн огноо/цагийн validation, хайлт, keyboard accessibility сайжруулсан. Энэ commit дээр GitHub Actions workflow run бүртгэгдээгүй; автомат CI шалгалт хийгдсэн гэж үзэхгүй.

## Production schema review notes (read-only, 2026-11-29)
- [x] `public.businesses` нь `owner_id -> public.profiles(id)` FK, `status`, `verified` баганатай.
- [x] `private.is_admin()` одоогийн helper байна; production функцэд өөрчлөлт хийгээгүй.
- [x] PostgreSQL 17.11, `extensions` болон `private` schema байна.
- [x] `btree_gist` extension боломжтой (`1.7`) боловч одоогоор installed биш; migration draft-д install алхам байгаа.
- [x] `appointment_*` хүснэгтүүд production-д байхгүй.
- [ ] Туршилтын орчинд `btree_gist` install, exclusion constraint, trigger compile болон давхар захиалгын тест ажиллуулах.
- [ ] Explicit table grants / Data API exposure, RLS owner/customer/admin isolation-ийг турших.
- [ ] Ажлын цаг, завсарлага, timezone шалгалтыг сервер талын availability/booking RPC-д нэмэх.

> Энэ review нь зөвхөн catalog болон SELECT уншилт байсан. Production schema, өгөгдөл, Auth, RLS, grants, extensions-д ямар ч өөрчлөлт оруулаагүй.

## Production schema review notes (read-only, 2026-11-29)
- [x] `public.businesses` нь `owner_id -> public.profiles(id)` FK, `status`, `verified` баганатай.
- [x] `private.is_admin()` одоогийн helper байна; production функцэд өөрчлөлт хийгээгүй.
- [x] PostgreSQL 17.11, `extensions` болон `private` schema байна.
- [x] `btree_gist` extension боломжтой (`1.7`) боловч одоогоор installed биш; migration draft-д install алхам байгаа.
- [x] `appointment_*` хүснэгтүүд production-д байхгүй.
- [ ] Туршилтын орчинд `btree_gist` install, exclusion constraint, trigger compile болон давхар захиалгын тест ажиллуулах.
- [ ] Explicit table grants / Data API exposure, RLS owner/customer/admin isolation-ийг турших.
- [ ] Ажлын цаг, завсарлага, timezone шалгалтыг сервер талын availability/booking RPC-д нэмэх.

> Энэ review нь зөвхөн catalog болон SELECT уншилт байсан. Production schema, өгөгдөл, Auth, RLS, grants, extensions-д ямар ч өөрчлөлт оруулаагүй.

## Availability and booking flow QA (design stage)
- [ ] Availability endpoint returns only UTC slot boundaries, never customer identifiers or notes.
- [ ] Public availability query verifies approved business, active service/staff and staff-service assignment.
- [ ] Staff-specific working hours override business defaults; missing staff day falls back to business hours.
- [ ] Breaks, closed days, local weekday and timezone conversion are enforced server-side.
- [ ] Pending/confirmed bookings suppress matching slots; cancelled bookings free the slot.
- [ ] Concurrent inserts for one staff/time yield exactly one success via exclusion constraint.
- [ ] Browser bundle and network payloads never contain service-role credentials.
- [ ] Trigger rejects unapproved businesses, inactive or unrelated service/staff, invalid duration, schedule/timezone mismatch and break overlap.
- [ ] Test the trigger against real PostgreSQL 17 in an isolated development database before release.

> Availability Edge Function is design-only and has not been implemented or deployed.
