# НИЙТ.мн — боломжит цаг ба захиалгын сервер урсгал

> Төлөв: техникийн зураглал / review. Edge Function болон SQL-ийг deploy хийгээгүй, migration ажиллуулаагүй.

## 1. Үүргийн хуваарилалт

### Боломжит цаг (public read)
`appointment-availability` Edge Function нь зөвхөн сул цагийн жагсаалт буцаана. Энэ нь public каталог боловч идэвхтэй захиалгын мөрүүдийг anon хэрэглэгчид шууд уншуулахгүй.

- Сервер талд Supabase service-role client ашиглан зөвхөн шаардлагатай талбаруудыг уншина.
- Service-role key зөвхөн Edge Function secret-д байна; browser bundle, HTML, GitHub Pages-д хэзээ ч оруулахгүй.
- Оролт: business_id, service_id, staff_id, local_date.
- Байгууллага approved эсэх, үйлчилгээ/ажилтан active эсэх, тухайн ажилтан үйлчилгээ үзүүлэх холбоостой эсэхийг шалгана.
- Ажлын цагийн timezone-г IANA нэрээр авна. Ажилтны тухайн өдрийн хуваарь байвал түүнийг, байхгүй бол байгууллагын ерөнхий хуваарийг хэрэглэнэ.
- Үйлчилгээний duration_minutes-аар слотын төгсгөлийг тооцно. Завсарлагатай огтлолцсон, ажлын цагт багтахгүй, pending/confirmed захиалгатай давхцсан слотыг буцаахгүй.
- Зөвхөн `starts_at` ба `ends_at` UTC timestamp-уудыг буцаана. Захиалагчийн ID, тэмдэглэл, утас, бусад хувийн мэдээлэл хэзээ ч буцаахгүй.
- CORS allowlist, input validation, request size limit, rate limit болон server-side error handling заавал байна. Public availability function дээр JWT шалгалтыг унтраах шаардлага гарвал зөвхөн энэ endpoint-д, бусад endpoint-д биш.

### Захиалга үүсгэх (authenticated)
Эхний хувилбарт хэрэглэгч одоогийн НИЙТ.мн бүртгэлээр нэвтэрч, Supabase client-ээр `appointment` мөр оруулж болно.

- RLS нь `customer_id = auth.uid()`, `status = pending`, approved business, active service/staff, staff-service холбоосыг шалгана.
- Database trigger нь ажлын цаг, timezone, завсарлага, үйлчилгээний үргэлжлэх хугацаа, business approval-ийг дахин шалгана.
- PostgreSQL exclusion constraint нь зэрэг ирсэн хоёр хүсэлт нэг ажилтны нэг цагийг эзлэхээс хамгаална.
- UI дээр сул харагдсан цагийг өөр хүн түрүүлж авсан бол insert нь constraint violation буцаана. UI үүнийг ойлгомжтой “энэ цаг саяхан захиалагдсан, өөр цаг сонгоно уу” гэж харуулна.
- Client нь customer_id-г зөвхөн session хэрэглэгчээр бөглөнө; өөр хэрэглэгчийн ID хүлээн авахгүй. Status-ийг зөвхөн pending-ээр эхлүүлнэ.

## 2. Цагийн бүс ба слотын дүрэм

- DB-д бүх захиалгын timestamp `timestamptz` / UTC утга байна.
- Ажлын цагийг байгууллагын IANA timezone-д тайлбарлана (Монголын default: `Asia/Ulaanbaatar`).
- Нэг байгууллагын бүх ерөнхий/ажилтны хуваарь нэг timezone ашиглана.
- `weekday` нь тухайн timezone дахь local date-ийн PostgreSQL DOW (Ням=0 ... Бямба=6).
- Слот нь `[starts_at, ends_at)` муж; яг залгаа цагууд хоорондоо давхцахгүй.
- Үйлчилгээний duration-ийг сервер талд дахин уншина; client-ээс ирсэн duration/price-д итгэхгүй.
- Одоогийн draft шөнийн дундуур дамнасан appointment-ийг хориглоно. Шөнийн үйлчилгээ шаардлагатай бол тусдаа бизнес дүрэм, хуваарийн загвар гаргана.
- DST шилжилттэй timezone-д байхгүй local time-ийг автоматаар боломжит гэж тооцохгүй; Edge Function тухайн өдрийн timezone conversion-ийг шалгана.

## 3. Сөрөг ба concurrency тест

1. Approved бус байгууллагаар availability авахад хоосон/зөвшөөрөгдөөгүй хариу.
2. Өөр байгууллагын service_id эсвэл staff_id нийлүүлбэл татгалзах.
3. Идэвхгүй үйлчилгээ/ажилтан болон холбоогүй staff-service хослолыг татгалзах.
4. Өдрийн эхлэх/дуусах хязгаар, завсарлагын яг өмнөх/дараах слот зөв гарах.
5. Pending болон confirmed захиалгатай давхцсан слотууд жагсаалтад гарахгүй.
6. Cancelled захиалгын цаг дахин боломжтой болно.
7. Хоёр client нэг сул цагт зэрэг INSERT хийхэд зөвхөн нэг нь амжилттай болно.
8. Хэрэглэгч өөр customer_id, өөр status, буруу duration, өөр business-ийн service/staff оруулж чадахгүй.
9. Business owner зөвхөн өөрийн байгууллагын захиалгыг батлах/цуцлах боломжтой; customer нь зөвхөн өөрийн захиалгыг цуцална.
10. Break time, closed day, staff override, business fallback, timezone mismatch болон DST edge case-ууд.
11. Availability response-д customer_id, customer_note, утас/имэйл болон бусад PII байхгүйг шалгах.
12. Service-role key HTML, GitHub Pages artifact, browser network response-д гараагүйг шалгах.

## 4. Одоогийн үлдсэн хязгаарлалт

- Одоогийн trigger нь service/staff active, business approved, service duration, schedule, break болон timezone-г шалгана.
- Availability Edge Function-ийн source code, deployment, rate limiter, integration test хараахан хийгдээгүй.
- Migration draft-ийг production эсвэл туршилтын database дээр ажиллуулаагүй. `btree_gist` extension install болон exclusion constraint-ийг бодит туршилтын орчинд баталгаажуулах шаардлагатай.
- Schedule өөрчлөх үед ирээдүйн захиалгатай зөрчилдөх эсэхийг owner dashboard дээр хадгалахаас өмнө шалгах тусдаа workflow хэрэгтэй.
- Мэдэгдэл, төлбөр, цуцлалтын хугацаа/буцаан олголт эхний хувилбарт хамрагдаагүй.
