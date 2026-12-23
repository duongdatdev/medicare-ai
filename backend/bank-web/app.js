(() => {
  const $ = (id) => document.getElementById(id);
  const elements = {
    video: $('video'), canvas: $('canvas'), scanner: $('scanner'), placeholder: $('scannerPlaceholder'), scanOverlay: $('scanOverlay'),
    cameraButton: $('cameraButton'), file: $('qrFile'), hint: $('scanHint'), access: $('accessCode'), reveal: $('revealCode'),
    empty: $('emptyReview'), transaction: $('transaction'), complete: $('scanComplete'), reviewStatus: $('reviewStatus'),
    footer: $('detailsFooter'), toast: $('toast'), payButton: $('payButton'),
  };
  const state = { stream: null, frame: 0, payload: '', content: '', sending: false, timer: 0, timerStarted: 0, statusOnly: false, statusEpoch: 0, toastTimer: 0 };
  const storedAccessCode = sessionStorage.getItem('dacn-bank-access-code');
  if (storedAccessCode) elements.access.value = storedAccessCode;

  const money = (amount) => new Intl.NumberFormat('vi-VN', { maximumFractionDigits: 0 }).format(amount) + ' ₫';
  function notify(message) {
    elements.toast.textContent = message;
    elements.toast.classList.add('show');
    clearTimeout(state.toastTimer);
    state.toastTimer = setTimeout(() => elements.toast.classList.remove('show'), 3200);
  }
  function getAccessCode() {
    const code = elements.access.value.trim();
    if (!code) {
      elements.access.focus();
      notify('Vui lòng nhập mã truy cập sandbox.');
      return '';
    }
    sessionStorage.setItem('dacn-bank-access-code', code);
    return code;
  }
  async function request(url, options = {}) {
    const code = getAccessCode();
    if (!code) throw new Error('missing_access_code');
    let response;
    try {
      response = await fetch(url, { ...options, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${code}`, ...(options.headers || {}) } });
    } catch {
      throw new Error('Không thể kết nối máy chủ sandbox. Vui lòng thử lại.');
    }
    let data = {};
    try { data = await response.json(); } catch {}
    if (!response.ok) throw new Error(data.message || `Yêu cầu thất bại (${response.status}).`);
    return data;
  }
  function showPending(text = 'Đang chờ bước xác nhận mô phỏng.') {
    $('statusPanel').classList.remove('confirmed');
    $('statusTitle').textContent = 'Chờ xác nhận';
    $('statusText').textContent = text;
    $('statusSymbol').innerHTML = '<svg viewBox="0 0 20 20" aria-hidden="true"><circle cx="10" cy="10" r="7"/><path d="M10 6v4l2.5 1.5"/></svg>';
    elements.reviewStatus.innerHTML = '<span></span> Chờ xác nhận';
  }
  function showPaid() {
    $('statusPanel').classList.add('confirmed');
    $('statusTitle').textContent = 'Đã xác nhận mô phỏng';
    $('statusText').textContent = 'Máy chủ sandbox đã ghi nhận trạng thái thanh toán.';
    $('statusSymbol').innerHTML = '<svg viewBox="0 0 20 20" aria-hidden="true"><path d="m4 10 4 4 8-9"/></svg>';
    elements.reviewStatus.innerHTML = '<span></span> Đã xác nhận';
    elements.reviewStatus.style.color = '#287a5e';
    elements.reviewStatus.style.background = '#eff9f3';
    clearInterval(state.timer);
    elements.payButton.disabled = true;
    elements.payButton.textContent = 'Đã xác nhận mô phỏng';
  }
  function renderPreview(details) {
    $('bankName').textContent = details.bankName || '—';
    $('accountName').textContent = details.accountName || '—';
    $('accountNo').textContent = details.accountNo || '—';
    $('amount').innerHTML = `${money(Number(details.amount) || 0).replace(/ ₫$/, '')} <span>₫</span>`;
    $('content').textContent = details.content || '—';
    state.content = details.content || '';
    elements.empty.hidden = true;
    elements.transaction.hidden = false;
    elements.complete.hidden = false;
    elements.payButton.disabled = false;
    elements.payButton.hidden = false;
    elements.payButton.textContent = 'Xác nhận thanh toán mô phỏng';
    elements.footer.querySelector('span').textContent = 'Chỉ có thể xác nhận giao dịch trong môi trường sandbox';
    showPending();
  }
  function stopCamera() {
    cancelAnimationFrame(state.frame);
    state.frame = 0;
    if (state.stream) state.stream.getTracks().forEach((track) => track.stop());
    state.stream = null;
    elements.video.srcObject = null;
    elements.scanner.classList.remove('active');
    elements.scanOverlay.hidden = true;
    elements.cameraButton.innerHTML = '<svg viewBox="0 0 20 20" aria-hidden="true"><rect x="3" y="6" width="10.8" height="9.5" rx="2"/><path d="m13.8 9 3.4-2v7l-3.4-2"/><circle cx="8.4" cy="10.8" r="2.1"/></svg><span>Mở camera</span>';
  }
  async function preview(payload) {
    if (state.sending) return;
    state.sending = true;
    state.statusEpoch++;
    clearInterval(state.timer);
    state.content = '';
    state.statusOnly = false;
    elements.transaction.hidden = true;
    elements.empty.hidden = false;
    elements.complete.hidden = true;
    elements.payButton.disabled = true;
    elements.reviewStatus.innerHTML = '<span></span> Đang kiểm tra';
    elements.reviewStatus.style.color = '';
    elements.reviewStatus.style.background = '';
    state.payload = payload;
    stopCamera();
    elements.cameraButton.disabled = true;
    elements.hint.textContent = 'Đang đọc thông tin mã QR với máy chủ sandbox…';
    try {
      const data = await request('/bank/api/preview', { method: 'POST', body: JSON.stringify({ payload }) });
      renderPreview(data);
      elements.hint.textContent = 'Mã đã đọc. Hãy kiểm tra thông tin giao dịch ở khung bên cạnh.';
      if (window.matchMedia('(max-width: 760px)').matches) {
        $('details-title').scrollIntoView({ behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth', block: 'start' });
      }
      notify('Đã đọc mã VietQR.');
    } catch (error) {
      if (error.message !== 'missing_access_code') notify(error.message);
      elements.hint.textContent = 'Không thể xem trước mã này. Kiểm tra mã truy cập hoặc thử quét lại.';
    } finally {
      state.sending = false;
      elements.cameraButton.disabled = false;
    }
  }
  function scanFrame() {
    if (!state.stream || elements.video.readyState < HTMLMediaElement.HAVE_ENOUGH_DATA) {
      state.frame = requestAnimationFrame(scanFrame);
      return;
    }
    const width = elements.video.videoWidth;
    const height = elements.video.videoHeight;
    if (width && height) {
      elements.canvas.width = width;
      elements.canvas.height = height;
      const context = elements.canvas.getContext('2d', { willReadFrequently: true });
      context.drawImage(elements.video, 0, 0, width, height);
      const image = context.getImageData(0, 0, width, height);
      const result = window.jsQR?.(image.data, width, height, { inversionAttempts: 'attemptBoth' });
      if (result?.data) { preview(result.data); return; }
    }
    state.frame = requestAnimationFrame(scanFrame);
  }
  async function startCamera() {
    if (state.stream) { stopCamera(); return; }
    if (!navigator.mediaDevices?.getUserMedia) {
      elements.hint.textContent = 'Thiết bị hoặc trình duyệt chưa hỗ trợ camera. Bạn có thể tải ảnh QR.';
      notify('Camera chưa khả dụng. Bạn có thể tải ảnh QR.');
      return;
    }
    try {
      state.stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: { ideal: 'environment' }, width: { ideal: 1280 }, height: { ideal: 720 } }, audio: false });
      elements.video.srcObject = state.stream;
      await elements.video.play();
      elements.scanner.classList.add('active');
      elements.scanOverlay.hidden = false;
      elements.cameraButton.innerHTML = '<svg viewBox="0 0 20 20" aria-hidden="true"><rect x="5" y="5" width="10" height="10" rx="2"/><path d="M7.5 10h5"/></svg><span>Tắt camera</span>';
      elements.hint.textContent = 'Camera đang hoạt động. Đưa mã QR vào trong khung.';
      state.frame = requestAnimationFrame(scanFrame);
    } catch (error) {
      stopCamera();
      const message = error.name === 'NotAllowedError' ? 'Bạn chưa cấp quyền camera. Hãy chọn ảnh QR hoặc bật quyền camera trong trình duyệt.' : 'Không mở được camera trên thiết bị này. Hãy thử tải ảnh QR.';
      elements.hint.textContent = message;
      notify(message);
    }
  }
  async function scanImage(file) {
    if (!file) return;
    if (!file.type.startsWith('image/')) { notify('Vui lòng chọn một ảnh QR.'); return; }
    if (!window.jsQR) { notify('Bộ đọc QR chưa sẵn sàng.'); return; }
    elements.hint.textContent = 'Đang quét ảnh QR…';
    try {
      const bitmap = await createImageBitmap(file);
      const scale = Math.min(1, 1400 / Math.max(bitmap.width, bitmap.height));
      const width = Math.round(bitmap.width * scale);
      const height = Math.round(bitmap.height * scale);
      elements.canvas.width = width;
      elements.canvas.height = height;
      const context = elements.canvas.getContext('2d', { willReadFrequently: true });
      context.drawImage(bitmap, 0, 0, width, height);
      bitmap.close();
      const image = context.getImageData(0, 0, width, height);
      const result = window.jsQR(image.data, width, height, { inversionAttempts: 'attemptBoth' });
      if (!result?.data) {
        elements.hint.textContent = 'Chưa tìm thấy mã QR trong ảnh. Hãy chọn ảnh rõ nét, đủ sáng.';
        notify('Không tìm thấy mã QR trong ảnh.');
        return;
      }
      await preview(result.data);
    } catch {
      elements.hint.textContent = 'Không thể đọc ảnh này. Hãy thử một ảnh QR khác.';
      notify('Không thể đọc ảnh đã chọn.');
    } finally {
      elements.file.value = '';
    }
  }
  async function pollStatus() {
    if (!state.content || document.hidden) return;
    const epoch = state.statusEpoch;
    const code = state.content;
    try {
      const data = await request(`/bank/api/status?code=${encodeURIComponent(code)}`);
      if (epoch === state.statusEpoch && code === state.content && data.paid) showPaid();
    } catch (error) {
      if (epoch !== state.statusEpoch || code !== state.content) return;
      clearInterval(state.timer);
      state.statusOnly = true;
      $('statusText').textContent = 'Chưa kiểm tra được trạng thái. Bạn có thể thử lại.';
      elements.payButton.disabled = false;
      elements.payButton.textContent = 'Kiểm tra trạng thái';
      notify(error.message);
    }
  }
  async function pay() {
    if (!state.payload || state.sending || elements.payButton.disabled) return;
    state.sending = true;
    elements.payButton.disabled = true;
    if (state.statusOnly) {
      try {
        await pollStatus();
        if (!elements.transaction.hidden && !$('statusPanel').classList.contains('confirmed')) {
          elements.payButton.disabled = false;
          elements.payButton.textContent = 'Kiểm tra trạng thái';
        }
      } finally { state.sending = false; }
      return;
    }
    elements.payButton.textContent = 'Đang gửi xác nhận…';
    try {
      const data = await request('/bank/api/pay', { method: 'POST', body: JSON.stringify({ payload: state.payload }) });
      if (data.success !== true) throw new Error('Máy chủ chưa xác nhận yêu cầu mô phỏng.');
      if (data.paid) {
        showPaid();
        elements.payButton.textContent = 'Đã xác nhận mô phỏng';
      } else {
        showPending('Yêu cầu đã gửi. Đang chờ máy chủ sandbox cập nhật trạng thái.');
        elements.payButton.textContent = 'Đang chờ xác nhận…';
        state.timerStarted = Date.now();
        clearInterval(state.timer);
        state.timer = setInterval(() => {
          if (Date.now() - state.timerStarted > 120000) {
            clearInterval(state.timer);
            state.statusOnly = true;
            $('statusText').textContent = 'Chưa có cập nhật. Bạn có thể kiểm tra lại trạng thái.';
            elements.payButton.disabled = false;
            elements.payButton.textContent = 'Kiểm tra trạng thái';
            return;
          }
          pollStatus();
        }, 3000);
        pollStatus();
      }
    } catch (error) {
      if (error.message !== 'missing_access_code') notify(error.message);
      elements.payButton.disabled = false;
      elements.payButton.textContent = 'Thử xác nhận lại';
    } finally {
      state.sending = false;
    }
  }
  elements.cameraButton.addEventListener('click', startCamera);
  elements.file.addEventListener('change', (event) => scanImage(event.target.files?.[0]));
  elements.access.addEventListener('change', () => {
    const value = elements.access.value.trim();
    if (value) sessionStorage.setItem('dacn-bank-access-code', value);
    else sessionStorage.removeItem('dacn-bank-access-code');
    if (value && state.payload && elements.transaction.hidden && !state.sending) preview(state.payload);
  });
  elements.reveal.addEventListener('click', () => {
    const visible = elements.access.type === 'text';
    elements.access.type = visible ? 'password' : 'text';
    elements.reveal.textContent = visible ? 'Hiện' : 'Ẩn';
    elements.reveal.setAttribute('aria-label', visible ? 'Hiện mã truy cập' : 'Ẩn mã truy cập');
  });
  $('copyContent').addEventListener('click', async () => {
    try { await navigator.clipboard.writeText(state.content); notify('Đã sao chép nội dung chuyển khoản.'); }
    catch { notify('Trình duyệt không cho phép sao chép.'); }
  });
  elements.payButton.addEventListener('click', pay);
  elements.access.addEventListener('keydown', (event) => { if (event.key === 'Enter' && state.payload) preview(state.payload); });
  window.addEventListener('pagehide', stopCamera);
})();
