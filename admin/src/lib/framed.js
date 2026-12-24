/**
 * Whether another page shows the panel inside itself. That page could lay its
 * own buttons over the panel and trick an admin into suspending someone. The
 * usual protection is a header that GitHub Pages cannot send.
 */
export function framed(view = window) {
  return view.top !== view.self;
}
