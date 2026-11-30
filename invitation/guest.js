'use strict';
const status = document.getElementById('copy-status');
if (navigator.clipboard && status) {
  for (const button of document.querySelectorAll('[data-copy]')) {
    button.hidden = false;
    button.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText(button.dataset.copy);
        status.textContent = '복사했어요.';
      } catch {
        status.textContent = '복사하지 못했어요. 화면에서 내용을 직접 선택해 주세요.';
      }
    });
  }
}
