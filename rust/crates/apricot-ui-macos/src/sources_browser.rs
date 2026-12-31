//! Native source browser. VoiceOver and keyboard context actions share one menu.
#![allow(unsafe_code)]

use crate::controls::{self, Button, List};
use apricot_shell::sources::{SourceBrowser, SourceSelection};
use objc2::rc::{Retained, Weak};
use objc2::runtime::{AnyObject, ProtocolObject};
use objc2::{DefinedClass, MainThreadMarker, MainThreadOnly, define_class, msg_send, sel};
use objc2_app_kit::{
    NSApplication, NSBackingStoreType, NSControlStateValueOn, NSEvent, NSEventType, NSMenu,
    NSMenuItem, NSModalResponseCancel, NSModalResponseOK, NSResponder, NSScrollView, NSTextField,
    NSWindow, NSWindowDelegate, NSWindowStyleMask,
};
use objc2_foundation::{NSObject, NSObjectProtocol, NSPoint, NSRect, NSSize, NSString, NSTimer};
use std::cell::RefCell;

#[derive(Default)]
pub struct DialogIvars {
    model: RefCell<Option<SourceBrowser>>,
    /// The actions of the open menu, by the tags of its items.
    menu_ids: RefCell<Vec<String>>,
    list: RefCell<Option<Retained<List>>>,
    result: RefCell<Option<SourceSelection>>,
}
define_class!(
    // SAFETY: NSObject supports subclassing and the modal loop owns the target.
    #[unsafe(super(NSObject))]
    #[thread_kind=MainThreadOnly]
    #[name="ApricotSourcesTarget"]
    #[ivars=DialogIvars]
    pub(crate) struct Dialog;
    unsafe impl NSObjectProtocol for Dialog {}
    unsafe impl NSWindowDelegate for Dialog {
        #[unsafe(method(windowShouldClose:))]
        fn window_should_close(&self,_:&NSWindow)->bool {NSApplication::sharedApplication(self.mtm()).stopModalWithCode(NSModalResponseCancel);false}
    }
    impl Dialog {
        /// AppKit drops the commands of a menu while a modal window is open,
        /// unless their target says it works then.
        #[unsafe(method(worksWhenModal))]
        fn works_when_modal(&self) -> bool {
            true
        }

        #[unsafe(method(open:))]
        fn open(&self,_:Option<&AnyObject>){let id=self.ivars().model.borrow().as_ref().and_then(|model|model.actions.first().map(|action|action.id.to_owned()));if let Some(id)=id{self.finish(id)}}
        #[unsafe(method(back:))]
        fn back(&self,_:Option<&AnyObject>){NSApplication::sharedApplication(self.mtm()).stopModalWithCode(NSModalResponseCancel);}
        #[unsafe(method(pollPreview:))]
        fn poll_preview(&self,_:Option<&AnyObject>){
            let preview=self.ivars().model.borrow().as_ref().and_then(|model|model.preview.clone());
            let row=self.ivars().list.borrow().as_ref().and_then(|list|list.selected());
            if let Some(message)=preview.and_then(|preview|preview.focus(row)){crate::announce::announce(self.mtm(),&message,true);}
        }
        #[unsafe(method(refreshRows:))]
        fn refresh_rows(&self,_:Option<&AnyObject>){
            let changes={
                let mut model=self.ivars().model.borrow_mut();
                let Some(model)=model.as_mut() else {return};
                let Some(refresh)=model.refresh.clone() else {return};
                refresh.changes(&mut model.rows)
            };
            if let Some(list)=self.ivars().list.borrow().as_ref(){for (index,row) in changes{list.set_row(index,&row);}}
        }
        #[unsafe(method(actions:))]
        fn actions(&self,_:Option<&AnyObject>){self.menu();}
        #[unsafe(method(chosen:))]
        fn chosen(&self,item:Option<&NSMenuItem>){let id=item.and_then(|item|usize::try_from(item.tag()).ok()).and_then(|index|self.ivars().menu_ids.borrow().get(index).cloned());if let Some(id)=id{self.finish(id)}}
    }
);

impl Dialog {
    fn finish(&self, action: String) {
        // The preview stays in the list; every other action closes it.
        if action == "quick_preview" {
            let preview = self
                .ivars()
                .model
                .borrow()
                .as_ref()
                .and_then(|model| model.preview.clone());
            if let Some(preview) = preview {
                crate::announce::announce(self.mtm(), &preview.toggle(), true);
                return;
            }
        }
        let index = self
            .ivars()
            .list
            .borrow()
            .as_ref()
            .and_then(|list| list.selected())
            .unwrap_or_default();
        *self.ivars().result.borrow_mut() = Some(SourceSelection { index, action });
        NSApplication::sharedApplication(self.mtm()).stopModalWithCode(NSModalResponseOK);
    }
    fn shortcut(&self, event: &NSEvent) -> bool {
        let Some(characters) = event.charactersIgnoringModifiers() else {
            return false;
        };
        let Some(chord) = crate::keys::chord(
            event.keyCode(),
            &characters.to_string(),
            controls::modifiers(event),
        ) else {
            return false;
        };
        let action = self.ivars().model.borrow().as_ref().and_then(|model| {
            model
                .actions
                .iter()
                .find(|action| {
                    !action.shortcut.is_empty() && chord.matches_configured(&action.shortcut)
                })
                .map(|action| action.id.to_owned())
        });
        if let Some(action) = action {
            // A held F8 turns the preview on or off once.
            if action != "quick_preview" || !event.isARepeat() {
                self.finish(action);
            }
            true
        } else {
            false
        }
    }
    fn menu_item(&self, label: &str) -> Retained<NSMenuItem> {
        // SAFETY: the menu and target remain live until the native popup exits.
        unsafe {
            let item = NSMenuItem::initWithTitle_action_keyEquivalent(
                NSMenuItem::alloc(self.mtm()),
                &NSString::from_str(label),
                Some(sel!(chosen:)),
                &NSString::from_str(""),
            );
            item.setTarget(Some(self));
            item
        }
    }
    /// The menu of the Actions button and of the list, with its actions kept
    /// for `chosen:`.
    fn action_menu(&self) -> Option<Retained<NSMenu>> {
        let mtm = self.mtm();
        let menu = NSMenu::new(mtm);
        menu.setAutoenablesItems(false);
        let model = self.ivars().model.borrow().clone()?;
        let row = self
            .ivars()
            .list
            .borrow()
            .as_ref()
            .and_then(|list| usize::try_from(list.selectedRow()).ok());
        let mut ids = Vec::new();
        for action in &model.actions {
            let label = action.label_for(row);
            let label = if action.shortcut.is_empty() {
                label.to_owned()
            } else {
                format!(
                    "{label}  {}",
                    apricot_core::shortcut::display_shortcut(&action.shortcut)
                )
            };
            let item = self.menu_item(&label);
            menu.addItem(&item);
            if action.choices.is_empty() {
                item.setTag(isize::try_from(ids.len()).unwrap_or(isize::MAX));
                ids.push(action.id.to_owned());
                continue;
            }
            let submenu = NSMenu::new(mtm);
            submenu.setAutoenablesItems(false);
            for (index, choice) in action.choices.iter().enumerate() {
                let choice = self.menu_item(choice);
                choice.setTag(isize::try_from(ids.len()).unwrap_or(isize::MAX));
                ids.push(action.choice_id(index));
                if action.chosen == Some(index) {
                    choice.setState(NSControlStateValueOn);
                }
                submenu.addItem(&choice);
            }
            item.setSubmenu(Some(&submenu));
        }
        self.ivars().menu_ids.replace(ids);
        Some(menu)
    }
    fn menu(&self) {
        let Some(menu) = self.action_menu() else {
            return;
        };
        if let Some(list) = self.ivars().list.borrow().as_ref() {
            let rect = list.rectOfRow(list.selectedRow().max(0));
            menu.popUpMenuPositioningItem_atLocation_inView(
                None,
                NSPoint::new(16.0, rect.origin.y + rect.size.height),
                Some(&**list),
            );
        }
    }
}

#[derive(Default)]
pub struct WindowIvars {
    target: RefCell<Option<Weak<Dialog>>>,
}
define_class!(
    // SAFETY: NSWindow supports subclassing; the target is held weakly.
    #[unsafe(super(NSWindow,NSResponder,NSObject))]
    #[thread_kind=MainThreadOnly]
    #[name="ApricotSourcesWindow"]
    #[ivars=WindowIvars]
    struct SourcesWindow;
    impl SourcesWindow {
        // AppKit asks for key equivalents only with a modifier; F8 and the
        // other bare keys come as plain key presses.
        #[unsafe(method(sendEvent:))]
        fn send_event(&self,event:&NSEvent){
            if event.r#type()==NSEventType::KeyDown
                && self.ivars().target.borrow().as_ref().and_then(Weak::load).is_some_and(|target|target.shortcut(event)){return;}
            // SAFETY: forwarding the same event to NSWindow.
            unsafe{msg_send![super(self),sendEvent:event]}
        }
        #[unsafe(method(performKeyEquivalent:))]
        fn perform_key_equivalent(&self,event:&NSEvent)->bool {
            let own=self.ivars().target.borrow().as_ref().and_then(Weak::load).is_some_and(|target|target.shortcut(event));
            // SAFETY: forwarding the same event to NSWindow.
            own||unsafe{msg_send![super(self),performKeyEquivalent:event]}
        }
    }
);

/// Chooses the menu item `label` in the open source window, as AppKit does
/// after the menu closed; `false` when `window` is another window.
#[cfg(debug_assertions)]
pub(crate) fn choose_in(window: &NSWindow, label: &str) -> bool {
    let Some(target) = window
        .downcast_ref::<SourcesWindow>()
        .and_then(|window| window.ivars().target.borrow().as_ref().and_then(Weak::load))
    else {
        return false;
    };
    let menu = target.action_menu().expect("the window has a menu");
    let index = menu.indexOfItemWithTitle(&NSString::from_str(label));
    assert!(index >= 0, "no {label} in the menu");
    menu.performActionForItemAtIndex(index);
    true
}

pub(crate) fn show(mtm: MainThreadMarker, model: &SourceBrowser) -> Option<SourceSelection> {
    let app = NSApplication::sharedApplication(mtm);
    let previous = app.keyWindow();
    let previous_focus = previous.as_ref().and_then(|window| window.firstResponder());
    let target: Retained<Dialog> = {
        let this = Dialog::alloc(mtm).set_ivars(DialogIvars::default());
        unsafe { msg_send![super(this), init] }
    };
    *target.ivars().model.borrow_mut() = Some(model.clone());
    let this = SourcesWindow::alloc(mtm).set_ivars(WindowIvars::default());
    // SAFETY: standard native window initialization on AppKit's main thread.
    let window: Retained<SourcesWindow> = unsafe {
        msg_send![super(this),initWithContentRect:NSRect::new(NSPoint::new(100.0,100.0),NSSize::new(820.0,560.0)),styleMask:NSWindowStyleMask::Titled|NSWindowStyleMask::Closable,backing:NSBackingStoreType::Buffered,defer:false]
    };
    *window.ivars().target.borrow_mut() = Some(Weak::from(&*target));
    unsafe { window.setReleasedWhenClosed(false) };
    window.setTitle(&NSString::from_str(&model.title));
    window.setDelegate(Some(ProtocolObject::from_ref(&*target)));
    let content = window.contentView()?;
    let prompt = NSTextField::labelWithString(&NSString::from_str(&model.prompt), mtm);
    prompt.setFrame(NSRect::new(
        NSPoint::new(12.0, 510.0),
        NSSize::new(796.0, 38.0),
    ));
    content.addSubview(&prompt);
    let list = List::new(mtm, &model.list_name);
    list.set_rows(
        model.rows.clone(),
        (!model.rows.is_empty()).then_some(model.selected.min(model.rows.len().saturating_sub(1))),
    );
    list.set_activate_action(&target, sel!(open:));
    list.set_context_menu_action(sel!(actions:));
    let scroll = NSScrollView::initWithFrame(
        NSScrollView::alloc(mtm),
        NSRect::new(NSPoint::new(12.0, 60.0), NSSize::new(796.0, 440.0)),
    );
    scroll.setDocumentView(Some(&list));
    scroll.setHasVerticalScroller(true);
    content.addSubview(&scroll);
    *target.ivars().list.borrow_mut() = Some(list.clone());
    let open = Button::new(
        mtm,
        model.actions.first().map_or("Open", |action| &action.label),
        &target,
        sel!(open:),
    );
    let actions = Button::new(mtm, &model.actions_button, &target, sel!(actions:));
    let back = Button::new(mtm, &model.back_button, &target, sel!(back:));
    back.setKeyEquivalent(&NSString::from_str("\u{1b}"));
    for (x, button) in [12.0, 192.0, 372.0]
        .into_iter()
        .zip([&open, &actions, &back])
    {
        button.setFrame(NSRect::new(NSPoint::new(x, 12.0), NSSize::new(168.0, 34.0)));
        content.addSubview(button);
    }
    controls::set_tab_order(&[&list, &open, &actions, &back]);
    window.setAutorecalculatesKeyViewLoop(false);
    window.setInitialFirstResponder(Some(&list));
    window.center();
    window.makeKeyAndOrderFront(None);
    window.makeFirstResponder(Some(&list));
    let every = |seconds, action| {
        // SAFETY: the target implements both actions and outlives the
        // timers, which are invalidated right after the modal loop.
        let timer = unsafe {
            NSTimer::timerWithTimeInterval_target_selector_userInfo_repeats(
                seconds, &target, action, None, true,
            )
        };
        crate::window::run_in_modal_loops(&timer);
        timer
    };
    let timers = [
        model
            .preview
            .as_ref()
            .map(|_| every(0.09, sel!(pollPreview:))),
        model
            .refresh
            .as_ref()
            .map(|_| every(0.3, sel!(refreshRows:))),
    ];
    let response = app.runModalForWindow(&window);
    for timer in timers.into_iter().flatten() {
        timer.invalidate();
    }
    if let Some(preview) = &model.preview {
        preview.stop();
    }
    window.setDelegate(None);
    window.orderOut(None);
    if let Some(previous) = previous {
        previous.makeKeyAndOrderFront(None);
        if let Some(focus) = previous_focus {
            previous.makeFirstResponder(Some(&focus));
        }
    }
    if response != NSModalResponseOK {
        return None;
    }
    target.ivars().result.take()
}
