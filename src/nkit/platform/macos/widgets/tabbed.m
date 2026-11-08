#import <Cocoa/Cocoa.h>

// Parking host for tabbed content (see gui/tabbed.nim).
//
// Non-current children are moved off-screen instead of hidden or
// removed: a hidden WKWebView reports document.hidden to the page and
// re-rasters on return, and removing a child tears down its layer tree
// so it comes back as a blank frame. Parked views stay parented and
// visible to the page, so media and timers keep running behind the
// current tab with no resume cost. Host children use manual frames
// (same as the nkit solver), so showing never stacks constraints.

static const CGFloat na_tabhost_parking_x = -10000.0;

void na_tabhost_show(void* hostPtr, void* childPtr) {
  NSView* host = (__bridge NSView*)hostPtr;
  NSView* child = (__bridge NSView*)childPtr;
  if (!host) {
    return;
  }
  NSRect bounds = host.bounds;
  NSRect current = NSMakeRect(0, 0, bounds.size.width, bounds.size.height);
  for (NSView* sub in [host subviews]) {
    // Never hidden: only the frame decides what is on screen.
    sub.hidden = NO;
    if (child && sub == child) {
      sub.frame = current;
    } else {
      NSRect f = sub.frame;
      f.origin.x = na_tabhost_parking_x;
      f.origin.y = 0;
      sub.frame = f;
    }
  }
}

double na_tabhost_parking_x_value(void) {
  return (double)na_tabhost_parking_x;
}
