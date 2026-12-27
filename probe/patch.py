import sys
p = "crates/ardia-app/tests/macos_harnesses/hosted_input.rs"
s = open(p).read()
a = "        let mut failed = 0;\n        for (name, check) in checks {\n"
assert s.count(a) == 1
s = s.replace(a, '''        let mut failed = 0;
        let only = std::env::var("ONLY").unwrap_or_default();
        let rounds: usize = std::env::var("ROUNDS").map_or(1, |n| n.parse().unwrap());
        if only == "probe" {
            for _ in 0..rounds {
                probe();
            }
            return 0;
        }
        let picked: Vec<_> = checks.iter().copied().filter(|(name, _)| name.contains(&only)).collect();
        for (name, check) in std::iter::repeat_n(picked, rounds).flatten() {
''')
b = "    pub fn run() -> i32 {\n"
assert s.count(b) == 1
s = s.replace(b, '''    fn probe() {
        let index = |w: &AnyObject| -> isize { unsafe { msg_send![w, orderedIndex] } };
        let in_order = |w: &AnyObject| -> bool {
            unsafe {
                let app: *mut AnyObject = msg_send![class!(NSApplication), sharedApplication];
                let list: Retained<AnyObject> = msg_send![app, orderedWindows];
                let has: Bool = msg_send![&*list, containsObject: w];
                has.as_bool()
            }
        };
        let say = |when: &str, a: &AnyObject, b: &AnyObject| {
            let (ia, ib, oa, ob) = (index(a), index(b), in_order(a), in_order(b));
            println!("probe {when}: index {ia} {ib} ordered {oa} {ob} listed {} {}",
                window_server_layer(a).is_ok(), window_server_layer(b).is_ok());
        };
        let (a, b) = (host_window(class!(NSWindow)), host_window(class!(NSWindow)));
        unsafe {
            let _: () = msg_send![class!(CATransaction), begin];
            let _: () = msg_send![&*a, orderBack: ptr::null_mut::<AnyObject>()];
            let _: () = msg_send![&*b, orderBack: ptr::null_mut::<AnyObject>()];
        }
        say("held", &a, &b);
        unsafe { let _: () = msg_send![&*b, orderFront: ptr::null_mut::<AnyObject>()]; }
        say("held, b to front", &a, &b);
        unsafe { let _: () = msg_send![class!(CATransaction), commit]; }
        say("committed", &a, &b);
        drop((a, b));
        let (a, b) = (host_window(class!(NSWindow)), host_window(class!(NSWindow)));
        unsafe {
            let _: () = msg_send![&*a, orderBack: ptr::null_mut::<AnyObject>()];
            let _: () = msg_send![&*b, orderBack: ptr::null_mut::<AnyObject>()];
        }
        say("shown at once", &a, &b);
    }

''' + b)
open(p, "w").write(s)
