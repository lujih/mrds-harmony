// Generate monochrome 24x24 SVG icons for the HarmonyOS app.
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const dir = 'E:/workspace/mrds/MrdsApp/entry/src/main/resources/base/media';
mkdirSync(dir, { recursive: true });

const head = '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">';
const icons = {
  ic_home: '<path fill="#FFFFFF" d="M12 3.1 3 10.4V21h6.3v-6.2h5.4V21H21V10.4L12 3.1Z"/>',
  ic_grid:
    '<path fill="#FFFFFF" d="M4 4h7v7H4V4Zm9 0h7v7h-7V4ZM4 13h7v7H4v-7Zm9 0h7v7h-7v-7Z"/>',
  ic_search:
    '<path fill="#FFFFFF" d="M10.5 3a7.5 7.5 0 0 1 5.9 12.1l4.3 4.3-1.4 1.4-4.3-4.3A7.5 7.5 0 1 1 10.5 3Zm0 2a5.5 5.5 0 1 0 0 11 5.5 5.5 0 0 0 0-11Z"/>',
  ic_user:
    '<path fill="#FFFFFF" d="M12 3a4.5 4.5 0 1 1 0 9 4.5 4.5 0 0 1 0-9Zm0 11c4.4 0 8 2.4 8 5.4V21H4v-1.6C4 16.4 7.6 14 12 14Z"/>',
  ic_back:
    '<path fill="#FFFFFF" d="M15.4 4.6 16.8 6l-6 6 6 6-1.4 1.4L8 12l7.4-7.4Z"/>',
  ic_chevron:
    '<path fill="#FFFFFF" d="M9.3 5.3 15.9 12l-6.6 6.7-1.4-1.4L13.1 12 7.9 6.7l1.4-1.4Z"/>',
  ic_heart:
    '<path fill="none" stroke="#FFFFFF" stroke-width="1.8" d="M12 20s-7.5-4.6-7.5-9.4A4.1 4.1 0 0 1 12 7.6a4.1 4.1 0 0 1 7.5 3C19.5 15.4 12 20 12 20Z"/>',
  ic_heart_fill:
    '<path fill="#FFFFFF" d="M12 20.4S3.8 15.2 3.8 10.1A4.6 4.6 0 0 1 12 6.8a4.6 4.6 0 0 1 8.2 3.3c0 5.1-8.2 10.3-8.2 10.3Z"/>',
  ic_share:
    '<path fill="#FFFFFF" d="M14 3h7v7h-2V6.4l-8.3 8.3-1.4-1.4L17.6 5H14V3ZM5 5h6v2H7v10h10v-4h2v6H5V5Z"/>',
  ic_link:
    '<path fill="#FFFFFF" d="M10.6 13.4a4 4 0 0 1 0-5.6l2.8-2.8a4 4 0 0 1 5.6 5.6l-1.4 1.4-1.4-1.4 1.4-1.4a2 2 0 0 0-2.8-2.8l-2.8 2.8a2 2 0 0 0 0 2.8l-1.4 1.4Zm-4.2-3a4 4 0 0 1 5.6 0l1.4 1.4-1.4 1.4-1.4-1.4a2 2 0 0 0-2.8 2.8l-1.4 1.4a4 4 0 0 1-0-5.6Z"/>',
  ic_play: '<path fill="#FFFFFF" d="M8 5.2 19 12 8 18.8V5.2Z"/>',
  ic_pause: '<path fill="#FFFFFF" d="M7 5h3.5v14H7V5Zm6.5 0H17v14h-3.5V5Z"/>',
  ic_fire:
    '<path fill="#FFFFFF" d="M13 2c.6 4-2.4 5.2-3.6 7.4-.9 1.7-.4 3.2.8 3.6.9.3 1.8-.3 2-1.4.6 1.2 2.6 1.6 3.6.2 1.8 3.1.4 7-3.9 7.9 4.9-2 7.6-5.7 6.7-10.1C18 6.4 15.4 3.9 13 2Z"/><path fill="#FFFFFF" d="M8.5 11.4c-2.2 1.9-3 4.5-2 6.9 1 2.4 3.6 3.7 6 3.7-2.1-1.1-3.1-3-2.4-4.9.4-1.2 1.4-2.1 1.4-3.4-1.4.6-2.6 0-3-2.3Z"/>',
  ic_clock:
    '<path fill="#FFFFFF" d="M12 3a9 9 0 1 1 0 18 9 9 0 0 1 0-18Zm0 2a7 7 0 1 0 0 14 7 7 0 0 0 0-14Zm-1 2h2v5.2l3.4 2-1 1.7L11 13.5V7Z"/>',
  ic_trash:
    '<path fill="#FFFFFF" d="M9 3h6l1 2h4v2H4V5h4l1-2Zm-3 6h12l-1 12H7L6 9Zm3.2 2 .6 8h1.9l-.5-8H9.2Zm5.3 0-.5 8h1.9l.6-8h-2Z"/>',
  ic_external:
    '<path fill="#FFFFFF" d="M13 3h8v8h-2V6.4l-7.3 7.3-1.4-1.4L17.6 5H13V3ZM5 5h6v2H7v10h10v-4h2v6H5V5Z"/>',
  ic_refresh:
    '<path fill="#FFFFFF" d="M12 4a8 8 0 0 1 7.7 5.8h-2.2A6 6 0 0 0 6.8 12H9l-3.5 4L2 12h2.3A8 8 0 0 1 12 4Zm6.7 8A8 8 0 0 1 4.3 14.2h2.2A6 6 0 0 0 17.2 12H15l3.5-4L22 12h-3.3Z"/>',
  ic_close:
    '<path fill="#FFFFFF" d="M6.4 5 12 10.6 17.6 5 19 6.4 13.4 12 19 17.6 17.6 19 12 13.4 6.4 19 5 17.6 10.6 12 5 6.4 6.4 5Z"/>',
  ic_settings:
    '<path fill="#FFFFFF" d="M12 8.5a3.5 3.5 0 1 1 0 7 3.5 3.5 0 0 1 0-7Zm8.4 3.5c0 .5 0 1-.1 1.4l2 1.6-2 3.4-2.4-.9c-.7.6-1.5 1.1-2.3 1.4L15.2 22h-4l-.4-2.5c-.9-.3-1.6-.8-2.3-1.4l-2.4.9-2-3.4 2-1.6c-.1-.5-.1-.9-.1-1.4s0-1 .1-1.4l-2-1.6 2-3.4 2.4.9c.7-.6 1.5-1.1 2.3-1.4L11.2 2h4l.4 2.5c.9.3 1.6.8 2.3 1.4l2.4-.9 2 3.4-2 1.6c.1.4.1.9.1 1.5Z"/>',
};

for (const [name, body] of Object.entries(icons)) {
  writeFileSync(join(dir, name + '.svg'), head + body + '</svg>', 'utf8');
}
console.log('icons written:', Object.keys(icons).length);
