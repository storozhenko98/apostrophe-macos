"""Native macOS WKWebView preview window.

Uses PyObjC to create a native NSWindow with WKWebView for rendering
the Markdown preview. This replaces WebKit2GTK which is unavailable on macOS.
"""

import logging
import math
import webbrowser
from pathlib import Path

from gi.repository import GLib, GObject

import objc
from AppKit import (
    NSWindow,
    NSWindowStyleMaskTitled,
    NSWindowStyleMaskClosable,
    NSWindowStyleMaskResizable,
    NSWindowStyleMaskMiniaturizable,
    NSBackingStoreBuffered,
    NSScreen,
    NSApp,
)
from Foundation import (
    NSObject,
    NSURL,
    NSMakeRect,
    NSURLRequest,
)
import WebKit as WK

from .helpers import get_media_path

logger = logging.getLogger('apostrophe')


class _MessageHandler(NSObject):
    """Objective-C delegate that receives JavaScript postMessage calls."""

    def initWithCallback_(self, callback):
        self = objc.super(_MessageHandler, self).init()
        if self is None:
            return None
        self._callback = callback
        return self

    def userContentController_didReceiveScriptMessage_(self, controller, message):
        name = message.name()
        body = message.body()
        self._callback(name, body)


class _NavigationDelegate(NSObject):
    """Handles navigation events from WKWebView."""

    def initWithCallbacks_(self, callbacks):
        self = objc.super(_NavigationDelegate, self).init()
        if self is None:
            return None
        self._callbacks = callbacks
        return self

    def webView_didFinishNavigation_(self, web_view, navigation):
        if 'finished' in self._callbacks:
            self._callbacks['finished']()

    def webView_decidePolicyForNavigationAction_decisionHandler_(
            self, web_view, action, handler):
        request = action.request()
        url = request.URL().absoluteString()

        # Allow initial loads and file:// URLs
        if action.navigationType() == WK.WKNavigationTypeOther or \
           url.startswith("file://") or url.startswith("about:"):
            handler(WK.WKNavigationActionPolicyAllow)
            return

        # Open external links in default browser
        if action.navigationType() == WK.WKNavigationTypeLinkActivated:
            webbrowser.open(url)
            handler(WK.WKNavigationActionPolicyCancel)
            return

        handler(WK.WKNavigationActionPolicyAllow)


class _WindowDelegate(NSObject):
    """Handles window close events."""

    def initWithCallback_(self, callback):
        self = objc.super(_WindowDelegate, self).init()
        if self is None:
            return None
        self._callback = callback
        return self

    def windowWillClose_(self, notification):
        if self._callback:
            self._callback()


class MacOSPreviewWindow(GObject.Object):
    """A native macOS preview window using WKWebView.

    Provides an interface compatible with what PreviewHandler expects,
    using a native NSWindow + WKWebView instead of WebKit2GTK.
    """

    __gsignals__ = {
        "rendered": (GObject.SIGNAL_RUN_LAST, None, ()),
        "closed": (GObject.SIGNAL_RUN_LAST, None, ()),
    }

    scroll_scale_ = 0.0
    top_margin_ = 0.0

    @GObject.Property(type=float)
    def scroll_scale(self):
        return self.scroll_scale_

    @scroll_scale.setter
    def scroll_scale(self, value):
        if not math.isclose(value, self.scroll_scale_, rel_tol=1e-5):
            self.scroll_scale_ = value
            if self._web_view:
                js = f"observer.setScrollScale({value})"
                self._web_view.evaluateJavaScript_completionHandler_(js, None)

    @GObject.Property(type=float)
    def top_margin(self):
        return self.top_margin_

    @top_margin.setter
    def top_margin(self, value):
        self.top_margin_ = value

    def __init__(self):
        super().__init__()
        self._window = None
        self._web_view = None
        self._message_handler = None
        self._nav_delegate = None
        self._window_delegate = None
        self._loading = False
        self._pending_html = None
        self._closed = False
        self._setup_window()

    def _setup_window(self):
        """Create the native NSWindow with WKWebView."""

        # Load scroll.js
        scroll_js_path = get_media_path("/media/js/scroll.js")
        if scroll_js_path:
            scroll_js = Path(scroll_js_path).read_text()
        else:
            scroll_js = ""
            logger.warning("scroll.js not found")

        # Configure WKWebView
        config = WK.WKWebViewConfiguration.alloc().init()
        content_controller = WK.WKUserContentController.alloc().init()

        # Add scroll.js as user script
        if scroll_js:
            script = WK.WKUserScript.alloc().initWithSource_injectionTime_forMainFrameOnly_(
                scroll_js,
                WK.WKUserScriptInjectionTimeAtDocumentStart,
                True
            )
            content_controller.addUserScript_(script)

        # Register message handlers
        self._message_handler = _MessageHandler.alloc().initWithCallback_(
            self._on_script_message)
        content_controller.addScriptMessageHandler_name_(
            self._message_handler, "scrollChanged")
        content_controller.addScriptMessageHandler_name_(
            self._message_handler, "rendered")

        config.setUserContentController_(content_controller)

        # Allow file:// access
        prefs = config.preferences()
        if hasattr(prefs, 'setValue_forKey_'):
            prefs.setValue_forKey_(True, "allowFileAccessFromFileURLs")

        # Create window
        screen = NSScreen.mainScreen()
        screen_frame = screen.visibleFrame()
        width = min(700, screen_frame.size.width * 0.4)
        height = min(900, screen_frame.size.height * 0.8)

        # Position to the right side of screen
        x = screen_frame.origin.x + screen_frame.size.width - width - 20
        y = screen_frame.origin.y + (screen_frame.size.height - height) / 2

        frame = NSMakeRect(x, y, width, height)

        style_mask = (NSWindowStyleMaskTitled |
                      NSWindowStyleMaskClosable |
                      NSWindowStyleMaskResizable |
                      NSWindowStyleMaskMiniaturizable)

        self._window = NSWindow.alloc().initWithContentRect_styleMask_backing_defer_(
            frame, style_mask, NSBackingStoreBuffered, False)
        self._window.setTitle_("Preview")
        self._window.setReleasedWhenClosed_(False)
        self._window.setMinSize_(NSMakeRect(0, 0, 300, 200).size)

        # Window delegate for close events
        self._window_delegate = _WindowDelegate.alloc().initWithCallback_(
            self._on_window_closed)
        self._window.setDelegate_(self._window_delegate)

        # Create WKWebView
        web_frame = NSMakeRect(0, 0, width, height)
        self._web_view = WK.WKWebView.alloc().initWithFrame_configuration_(
            web_frame, config)
        self._web_view.setAutoresizingMask_(
            0x02 | 0x10)  # NSViewWidthSizable | NSViewHeightSizable

        # Navigation delegate
        self._nav_delegate = _NavigationDelegate.alloc().initWithCallbacks_({
            'finished': self._on_load_finished,
        })
        self._web_view.setNavigationDelegate_(self._nav_delegate)

        self._window.setContentView_(self._web_view)

    def _on_script_message(self, name, body):
        """Handle messages from JavaScript."""
        if name == "scrollChanged":
            try:
                value = float(body)
                if not math.isclose(value, self.scroll_scale_, rel_tol=1e-4):
                    self.scroll_scale_ = value
                    GLib.idle_add(self.notify, "scroll_scale")
            except (TypeError, ValueError):
                pass
        elif name == "rendered":
            GLib.idle_add(self.emit, "rendered")

    def _on_load_finished(self):
        """Called when WKWebView finishes loading."""
        if self._pending_html:
            html = self._pending_html
            self._pending_html = None
            self.load_html(html, "file://localhost/")
        else:
            self._loading = False

    def _on_window_closed(self):
        """Called when the native window is closed."""
        # Clean up native references before notifying GObject land.
        # The NSWindow is already closing, so nil out delegates to prevent
        # Cocoa from calling back into deallocated Python objects.
        if self._web_view:
            self._web_view.setNavigationDelegate_(None)
            content_controller = self._web_view.configuration().userContentController()
            content_controller.removeScriptMessageHandlerForName_("scrollChanged")
            content_controller.removeScriptMessageHandlerForName_("rendered")
        if self._window:
            self._window.setDelegate_(None)

        self._closed = True

        # Defer GObject signal emission to avoid PyObjC/GObject conflicts
        def _emit_closed():
            self.emit("closed")
            return False
        GLib.idle_add(_emit_closed)

    def load_html(self, html, base_url="file://localhost/"):
        """Load HTML content into the web view."""
        if self._closed or not self._web_view:
            return
        if self._loading:
            self._pending_html = html
            return

        self._loading = True
        nsurl = NSURL.URLWithString_(base_url)
        self._web_view.loadHTMLString_baseURL_(html, nsurl)

    def show(self):
        """Show the preview window."""
        if self._closed:
            # Recreate window if it was closed
            self._closed = False
            self._setup_window()
        self._window.makeKeyAndOrderFront_(None)

    def hide(self):
        """Hide the preview window."""
        if self._window and not self._closed:
            self._window.orderOut_(None)

    def close(self):
        """Close and clean up the preview window."""
        if self._window and not self._closed:
            self._closed = True
            if self._web_view:
                self._web_view.setNavigationDelegate_(None)
            self._window.setDelegate_(None)
            self._window.close()

    def set_title(self, title):
        """Set the window title."""
        if self._window and not self._closed:
            self._window.setTitle_(title)

    def is_visible(self):
        """Check if the window is visible."""
        return self._window and not self._closed and self._window.isVisible()

    def get_estimated_load_progress(self):
        """Compatibility with WebKit2GTK interface."""
        if self._web_view and not self._closed:
            return self._web_view.estimatedProgress()
        return 0

    @property
    def loading(self):
        return self._loading
