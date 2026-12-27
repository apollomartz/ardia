
#[test]
fn zz_probe() {
    for from in [0, 1] {
        for unpin in [false, true] {
            let whole = true;
            let mut scene = Scene::new(false, None);
            let pin = |p| ardia_state::actions::GroupPatch { pinned: Some(p), ..ardia_state::actions::GroupPatch::default() };
            let group = scene.named(OUTER, 0);
            scene.w.act(Action::UpdateGroup { group, patch: pin(true) });
            let made = scene.w.act(Action::NewTab { window: scene.windows[1 - from].clone(), tab: NewTab::default() });
            let group = scene.named(OUTER, 1 - from);
            scene.w.act(Action::AddToGroup { group, tabs: vec![made.tab.expect("a New Tab page")] });
            if whole {
                let group = scene.named(OUTER, from);
                scene.w.act(Action::CloseGroup { group });
            } else {
                for name in ["one", "two"] {
                    let tabs = vec![page(&scene, name, from)];
                    let _ = scene.w.try_act(Action::CloseTabs { tabs, last_closes_window: false });
                }
            }
            let show = |s: &Scene| s.w.state.groups.values().map(|g| format!("{}/{}/{}={}/{} {:?}", g.window_id, g.name, g.id, g.pin_key(), if g.pinned { "P" } else { "F" }, g.tab_ids.iter().map(|t| s.w.state.tabs[t].url.replace("https://", "").replace(".example/", "")).collect::<Vec<_>>())).collect::<Vec<_>>();
            println!("OPERA from {from} unpin {unpin} closed {:?} saved {}+{}", show(&scene), scene.w.state.closed.tabs.len(), scene.w.state.closed.groups.len());
            let left = scene.w.state.groups.values().find(|g| g.name == OUTER).map(|g| g.id.clone());
            if let Some(group) = left { if unpin { scene.w.act(Action::UpdateGroup { group, patch: pin(false) }); } }
            println!("OPERA from {from} unpin {unpin} unpinned {:?}", show(&scene));
            for _ in 0..2 { let _ = scene.w.try_act(Action::ReopenClosed { window: None }); }
            println!("OPERA from {from} unpin {unpin} reopened {:?}", show(&scene));
        }
    }
}
