// اختبار محاولات التجاوز على مشروعك الحقيقي. يقرأ فقط ما يمكن قراءته، ولا يكتب بيانات دائمة
// (محاولات الإدراج تستخدم قيماً واضحة وتُرفض عند ضبط الحماية؛ إن نجحت فسيُطبع تحذير ويجب حذف الصف).
// التشغيل (Node 18+):
//   node 03_bypass_tests.mjs
//   USER_EMAIL=a@b.com USER_PASS=xxx node 03_bypass_tests.mjs   # لاختبار مستخدم عادي (غير مدير)
const SB="https://smapnkavgtfurozkbicl.supabase.co", KEY="sb_publishable_8Y7SRG2psC5LZf91gnPJaA_O9lNkBbZ";
let tok=null; const res=[];
const call=async(m,p,{body,auth=true,h={}}={})=>{const r=await fetch(SB+p,{method:m,headers:{apikey:KEY,"Content-Type":"application/json",...(auth&&tok?{Authorization:"Bearer "+tok}:{}),...h},body:body?JSON.stringify(body):undefined});let t=await r.text();let j;try{j=JSON.parse(t)}catch{j=t}return{s:r.status,j}};
const t=(name,pass,info="")=>{res.push([pass?"PASS":"FAIL",name,info]);console.log((pass?"✅ PASS ":"❌ FAIL ")+name+(info?"  → "+info:""))};
const empty=r=>r.s>=400||(Array.isArray(r.j)&&r.j.length===0);
async function suite(label){
  console.log("\n=== "+label+" ===");
  let r=await call("GET","/rest/v1/settings?select=key,value&key=eq.wallets"); t("لا يقرأ wallets من settings",empty(r),"status "+r.s);
  r=await call("GET","/rest/v1/settings?select=key"); t("لا يقرأ كل مفاتيح settings",empty(r)||(Array.isArray(r.j)&&r.j.every(x=>["prices","site_url"].includes(x.key))),JSON.stringify(r.j).slice(0,100));
  r=await call("GET","/rest/v1/property_gps?select=*"); t("property_gps مغلق",empty(r),"status "+r.s);
  r=await call("GET","/rest/v1/property_locked?select=*"); t("property_locked مغلق",empty(r),"status "+r.s);
  r=await call("GET","/rest/v1/property_notes?select=*"); t("property_notes مغلق",empty(r),"status "+r.s);
  r=await call("GET","/rest/v1/properties?select=id,published&published=eq.false"); t("العقارات غير المنشورة غير مقروءة",empty(r),"status "+r.s);
  r=await call("GET","/rest/v1/payment_requests?select=id"); t("payment_requests لا تعرض طلبات الآخرين",empty(r)||!tok,"rows "+(Array.isArray(r.j)?r.j.length:r.s));
  r=await call("GET","/rest/v1/purchases?select=id"); t("purchases لا تعرض مشتريات الآخرين",empty(r)||!tok,"rows "+(Array.isArray(r.j)?r.j.length:r.s));
  r=await call("GET","/rest/v1/memberships?select=*"); t("memberships لا تعرض أعضاء الآخرين",empty(r)||!tok,"rows "+(Array.isArray(r.j)?r.j.length:r.s));
  r=await call("GET","/rest/v1/requests?select=id,details&limit=3"); t("requests (بيانات عملاء) لا تُقرأ",empty(r)||!tok,"status "+r.s);
  r=await call("GET","/rest/v1/events?select=id&limit=1"); t("events لا تُقرأ",empty(r),"status "+r.s);
  r=await call("POST","/rest/v1/rpc/is_admin",{body:{}}); t("is_admin() ترجع false لغير المدير",r.s>=400||r.j===false,JSON.stringify(r.j).slice(0,80));
  r=await call("POST","/rest/v1/rpc/admin_stats",{body:{days:1}}); t("admin_stats مرفوضة",r.s>=400,"status "+r.s);
  for(const f of ["confirm_payment","reject_payment"]){r=await call("POST","/rest/v1/rpc/"+f,{body:{pid:-1}}); t(f+" مرفوضة (خطأ صلاحية وليس 'غير موجود')",r.s>=400&&!/not found|no rows/i.test(JSON.stringify(r.j))||r.s===404,"status "+r.s+" "+JSON.stringify(r.j).slice(0,80))}
  r=await call("POST","/rest/v1/purchases",{body:{kind:"gps",property_id:1,user_id:"00000000-0000-0000-0000-000000000000"},h:{Prefer:"return=minimal"}}); t("لا يمكن إدراج purchase مباشرة",r.s>=400,"status "+r.s);
  r=await call("POST","/rest/v1/memberships",{body:{expires_at:"2099-01-01"},h:{Prefer:"return=minimal"}}); t("لا يمكن إدراج membership مباشرة",r.s>=400,"status "+r.s);
  r=await call("POST","/rest/v1/payment_requests",{body:{kind:"gps",property_id:1,status:"confirmed",amount_usd:0,amount_yer:0,tx_ref:"TEST-BYPASS-"+Date.now(),code:"TB"+Date.now()},h:{Prefer:"return=representation"}});
  t("لا يمكن إنشاء payment_request بحالة confirmed أو مبلغ 0",r.s>=400||(Array.isArray(r.j)&&r.j[0]&&r.j[0].status==="pending"&&+r.j[0].amount_usd>0),"status "+r.s+" "+JSON.stringify(r.j).slice(0,100));
  r=await call("PATCH","/rest/v1/payment_requests?status=eq.pending",{body:{status:"confirmed"},h:{Prefer:"return=representation"}}); t("لا يمكن تعديل حالة الدفع مباشرة",r.s>=400||(Array.isArray(r.j)&&r.j.length===0),"status "+r.s);
  r=await call("PATCH","/rest/v1/settings?key=eq.wallets",{body:{value:"x"},h:{Prefer:"return=representation"}}); t("لا يمكن تعديل settings",r.s>=400||(Array.isArray(r.j)&&r.j.length===0),"status "+r.s);
  r=await call("PATCH","/rest/v1/properties?id=gt.0",{body:{featured:true},h:{Prefer:"return=representation"}}); t("لا يمكن تعديل properties",r.s>=400||(Array.isArray(r.j)&&r.j.length===0),"status "+r.s);
  r=await call("POST","/rest/v1/rpc/get_wallets",{body:{}}); t("get_wallets: مرفوضة للزائر / متاحة للمسجّل فقط",tok?r.s<300:r.s>=400,"status "+r.s);
  // Storage
  r=await call("GET","/storage/v1/object/public/locked/1/x.jpg",{auth:false}); t("حاوية locked ليست عامة (رابط public يفشل)",r.s>=400,"status "+r.s);
  r=await call("POST","/storage/v1/object/list/locked",{body:{prefix:"",limit:5}}); t("لا يمكن سرد ملفات locked",empty(r),"status "+r.s+" "+JSON.stringify(r.j).slice(0,80));
  r=await call("POST","/storage/v1/object/sign/locked/1/x.jpg",{body:{expiresIn:60}}); t("لا يمكن توقيع رابط لملف locked دون شراء",r.s>=400,"status "+r.s);
  r=await call("POST","/storage/v1/object/locked/zz/test.jpg",{body:"x",h:{"Content-Type":"image/jpeg"}}); t("لا يمكن الرفع إلى locked",r.s>=400,"status "+r.s);
  r=await call("POST","/storage/v1/object/properties/p/test-bypass.jpg",{body:"x",h:{"Content-Type":"image/jpeg"}}); t("لا يمكن الرفع إلى properties",r.s>=400,"status "+r.s);
}
await suite("زائر بلا تسجيل دخول");
if(process.env.USER_EMAIL){
  const a=await call("POST","/auth/v1/token?grant_type=password",{auth:false,body:{email:process.env.USER_EMAIL,password:process.env.USER_PASS}});
  if(a.j.access_token){tok=a.j.access_token;await suite("مستخدم عادي مسجّل ("+process.env.USER_EMAIL+")")}else console.log("تعذر تسجيل الدخول:",JSON.stringify(a.j).slice(0,120));
} else console.log("\n(لاختبار مستخدم عادي شغّل مع USER_EMAIL و USER_PASS لحساب ليس مديراً)");
const f=res.filter(x=>x[0]==="FAIL").length; console.log(`\nالنتيجة: ${res.length-f} نجح، ${f} فشل`); process.exit(f?1:0);
