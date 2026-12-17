# TZ Sign No-JB — Render Free Docker Web Service
# Build ZSign in the image; run PHP/Apache on Render's assigned PORT.

FROM debian:bookworm-slim AS zsign-build
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates git make g++ pkg-config libssl-dev \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /src
RUN git clone --depth 1 https://github.com/zhlynn/zsign.git
WORKDIR /src/zsign/build/linux
RUN make clean && make
RUN set -eux; \
    BIN="$(find /src/zsign -type f -name zsign -perm /111 | head -n 1)"; \
    test -n "$BIN"; mkdir -p /out; cp "$BIN" /out/zsign

FROM php:8.3-apache-bookworm
RUN apt-get update && apt-get install -y --no-install-recommends libssl3 ca-certificates \
    && rm -rf /var/lib/apt/lists/*
COPY --from=zsign-build /out/zsign /usr/local/bin/zsign
RUN chmod 0755 /usr/local/bin/zsign \
 && mkdir -p /var/www/html/public/api /tmp/tz-sign-jobs \
 && chown -R www-data:www-data /tmp/tz-sign-jobs /var/www/html

RUN cat > /usr/local/etc/php/conf.d/tz-sign.ini <<'INI'
file_uploads=On
upload_max_filesize=90M
post_max_size=95M
max_execution_time=900
max_input_time=900
memory_limit=128M
display_errors=Off
log_errors=On
expose_php=Off
INI

RUN cat > /etc/apache2/sites-available/000-default.conf <<'APACHE'
<VirtualHost *:10000>
    DocumentRoot /var/www/html/public
    <Directory /var/www/html/public>
        Options -Indexes
        AllowOverride None
        Require all granted
    </Directory>
    ErrorLog ${APACHE_LOG_DIR}/error.log
    CustomLog ${APACHE_LOG_DIR}/access.log combined
</VirtualHost>
APACHE

RUN cat > /usr/local/bin/tz-sign-start <<'SH'
#!/bin/sh
set -eu
PORT="${PORT:-10000}"
sed -i "s/Listen 80/Listen ${PORT}/" /etc/apache2/ports.conf
sed -i "s/<VirtualHost \\*:10000>/<VirtualHost *:${PORT}>/" /etc/apache2/sites-available/000-default.conf
exec apache2-foreground
SH
RUN chmod +x /usr/local/bin/tz-sign-start

RUN cat > /var/www/html/public/index.html <<'HTML'
<!doctype html>
<html lang="vi"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="theme-color" content="#fff"><title>TZ Sign</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#f5f6f8;color:#16181d;font:16px -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
main{max-width:560px;margin:auto;padding:28px 18px 48px}.brand{display:flex;align-items:center;gap:12px;margin:8px 0 24px}
.logo{width:48px;height:48px;border-radius:14px;background:#fff;border:1px solid #e4e6eb;display:grid;place-items:center;font-weight:800;color:#d92332;font-size:22px}
h1{font-size:25px;margin:0}p.sub{margin:4px 0 0;color:#737985;font-size:13px}
.panel{background:#fff;border:1px solid #e6e8ed;border-radius:18px;padding:18px;margin:14px 0;box-shadow:0 5px 22px #10182808}
label{display:block;font-weight:650;font-size:14px;margin:13px 0 7px}
input{width:100%;padding:13px;border:1px solid #dfe2e8;border-radius:11px;background:#fff;font:inherit}
small,.hint{color:#777f8c;font-size:12px;line-height:1.5}
button{width:100%;border:0;border-radius:12px;padding:15px;background:#d92332;color:#fff;font-size:16px;font-weight:700;margin-top:18px}
button:disabled{opacity:.5}#status{white-space:pre-wrap;margin-top:14px;font-size:13px;line-height:1.5}
.warn{background:#fff8e8;border:1px solid #f3dfae;padding:12px;border-radius:12px;color:#755318;font-size:12px;line-height:1.5}
footer{text-align:center;color:#8a909b;font-size:11px;margin-top:24px}
</style></head><body><main>
<div class="brand"><div class="logo">TZ</div><div><h1>TZ Sign</h1><p class="sub">IPA Signing · No Jailbreak</p></div></div>
<div class="warn">Máy chủ thử nghiệm miễn phí. Chỉ tải chứng chỉ lên máy chủ bạn tin cậy. Tệp được xử lý tạm thời và xóa sau yêu cầu. Không dùng để lưu trữ lâu dài.</div>
<form id="signForm" class="panel">
<label for="token">Mã truy cập máy chủ</label><input id="token" type="password" autocomplete="off" required placeholder="Nhập TZ_SIGN_TOKEN">
<label for="ipa">Tệp IPA</label><input id="ipa" type="file" accept=".ipa,application/octet-stream" required>
<label for="p12">Chứng chỉ (.p12 / .pfx)</label><input id="p12" type="file" accept=".p12,.pfx" required>
<label for="password">Mật khẩu chứng chỉ</label><input id="password" type="password" autocomplete="new-password" required>
<label for="profile">Provisioning Profile (.mobileprovision)</label><input id="profile" type="file" accept=".mobileprovision" required>
<label for="bundle">Bundle ID mới (không bắt buộc)</label><input id="bundle" type="text" placeholder="com.example.app">
<button id="submit" type="submit">Ký IPA bằng ZSign</button><div id="status" role="status" aria-live="polite"></div>
</form>
<div class="panel hint"><b>Yêu cầu:</b> chứng chỉ ký hợp lệ, private key trong P12 và provisioning profile tương thích với Bundle ID, entitlement và thiết bị. ZSign không cấp chứng chỉ Apple. Không phải mọi IPA đều cài được sau khi ký lại.</div>
<footer>TZ Sign · No-JB · Safari Web</footer></main>
<script>
const form=document.getElementById('signForm'),btn=document.getElementById('submit'),statusBox=document.getElementById('status');
form.addEventListener('submit',async e=>{
 e.preventDefault();
 const ipa=document.getElementById('ipa').files[0],p12=document.getElementById('p12').files[0],profile=document.getElementById('profile').files[0];
 if(!ipa||!p12||!profile){statusBox.textContent='Vui lòng chọn đủ IPA, chứng chỉ và provisioning profile.';return}
 if(ipa.size>90*1024*1024){statusBox.textContent='IPA vượt giới hạn 90 MB.';return}
 const data=new FormData();data.append('ipa',ipa);data.append('p12',p12);data.append('profile',profile);
 data.append('password',document.getElementById('password').value);data.append('bundle_id',document.getElementById('bundle').value);
 btn.disabled=true;statusBox.textContent='Đang tải lên và ký IPA. Không đóng Safari…';
 try{
  const r=await fetch('./api/sign.php',{method:'POST',headers:{'Authorization':'Bearer '+document.getElementById('token').value},body:data});
  if(!r.ok)throw new Error((await r.text())||('HTTP '+r.status));
  const blob=await r.blob(),url=URL.createObjectURL(blob),a=document.createElement('a');
  a.href=url;a.download='TZ-Signed.ipa';document.body.appendChild(a);a.click();a.remove();URL.revokeObjectURL(url);
  statusBox.textContent='Đã ký xong. Kiểm tra thư mục Tải về trong ứng dụng Tệp.';
 }catch(err){statusBox.textContent='Lỗi: '+err.message}
 finally{btn.disabled=false}
});
</script></body></html>
HTML

RUN cat > /var/www/html/public/api/sign.php <<'PHP'
<?php
declare(strict_types=1);
header('Cache-Control: no-store');
function respond(int $code,string $message): void {
    http_response_code($code);
    header('Content-Type: text/plain; charset=utf-8');
    echo $message;
}
if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    header('Content-Type: application/json; charset=utf-8');
    echo json_encode(['ok'=>true,'service'=>'TZ Sign','engine'=>'ZSign']);
    exit;
}
$secret=getenv('TZ_SIGN_TOKEN') ?: '';
$given=preg_replace('/^Bearer\\s+/i','',$_SERVER['HTTP_AUTHORIZATION'] ?? '');
if ($secret==='' || !hash_equals($secret,$given)) { respond(401,'Mã truy cập sai hoặc máy chủ chưa cấu hình TZ_SIGN_TOKEN.'); exit; }
if (!function_exists('proc_open')) { respond(500,'PHP proc_open chưa được bật.'); exit; }
foreach(['ipa','p12','profile'] as $field) {
    if (!isset($_FILES[$field]) || $_FILES[$field]['error']!==UPLOAD_ERR_OK) { respond(400,'Thiếu tệp hoặc lỗi tải lên: '.$field); exit; }
}
$ipa=$_FILES['ipa'];$p12=$_FILES['p12'];$profile=$_FILES['profile'];
if ($ipa['size']>90*1024*1024) { respond(413,'IPA vượt giới hạn 90 MB.'); exit; }
if ($p12['size']>10*1024*1024 || $profile['size']>10*1024*1024) { respond(413,'Chứng chỉ hoặc profile quá lớn.'); exit; }
$ext=strtolower(pathinfo($p12['name'],PATHINFO_EXTENSION));
if (!in_array($ext,['p12','pfx'],true)) { respond(400,'Chứng chỉ phải là .p12 hoặc .pfx.'); exit; }
$password=(string)($_POST['password'] ?? '');
if ($password==='' || strlen($password)>512) { respond(400,'Mật khẩu chứng chỉ không hợp lệ.'); exit; }
$bundle=trim((string)($_POST['bundle_id'] ?? ''));
if ($bundle!=='' && !preg_match('/^[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)+$/',$bundle)) { respond(400,'Bundle ID không đúng định dạng.'); exit; }
$job=sys_get_temp_dir().'/tz-sign-'.bin2hex(random_bytes(12));
if (!mkdir($job,0700,true)) { respond(500,'Không tạo được thư mục tạm.'); exit; }
$cleanup=function() use($job) {
    if (!is_dir($job)) return;
    $it=new RecursiveIteratorIterator(new RecursiveDirectoryIterator($job,FilesystemIterator::SKIP_DOTS),RecursiveIteratorIterator::CHILD_FIRST);
    foreach($it as $f) { $f->isDir()?@rmdir($f->getPathname()):@unlink($f->getPathname()); }
    @rmdir($job);
};
try {
    if (!move_uploaded_file($ipa['tmp_name'],$job.'/input.ipa') ||
        !move_uploaded_file($p12['tmp_name'],$job.'/certificate.'.$ext) ||
        !move_uploaded_file($profile['tmp_name'],$job.'/profile.mobileprovision')) {
        throw new RuntimeException('Không lưu được tệp tải lên.');
    }
    $cmd=['/usr/local/bin/zsign','-f','-k',$job.'/certificate.'.$ext,'-p',$password,
          '-m',$job.'/profile.mobileprovision','-o',$job.'/signed.ipa','-z','6'];
    if ($bundle!=='') { $cmd[]='-b';$cmd[]=$bundle; }
    $cmd[]=$job.'/input.ipa';
    $spec=[0=>['pipe','r'],1=>['pipe','w'],2=>['pipe','w']];
    $proc=proc_open($cmd,$spec,$pipes,$job);
    if (!is_resource($proc)) throw new RuntimeException('Không khởi chạy được ZSign.');
    fclose($pipes[0]);
    $stdout=stream_get_contents($pipes[1]);$stderr=stream_get_contents($pipes[2]);
    fclose($pipes[1]);fclose($pipes[2]);$exit=proc_close($proc);
    $out=$job.'/signed.ipa';
    if ($exit!==0 || !is_file($out) || filesize($out)===0) {
        error_log('TZ Sign ZSign error: '.substr((string)$stderr.' '.(string)$stdout,0,3000));
        throw new RuntimeException('ZSign không ký được IPA. Hãy kiểm tra P12, mật khẩu, profile và Bundle ID.');
    }
    header('Content-Type: application/octet-stream');
    header('Content-Disposition: attachment; filename="TZ-Signed.ipa"');
    header('Content-Length: '.filesize($out));
    readfile($out);
} catch (Throwable $e) {
    error_log('TZ Sign: '.$e->getMessage());
    respond(422,$e->getMessage());
} finally {
    $cleanup();
}
PHP

ENV PORT=10000
EXPOSE 10000
CMD ["/usr/local/bin/tz-sign-start"]
