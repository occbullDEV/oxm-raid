local _,A=...
-- Private stylesheet. No SavedVariables, global font changes or theme editor.
local T={
    width=1234,height=732,
    media="Interface\\AddOns\\OXMRaid\\Media\\",
    fonts="Interface\\AddOns\\OXMRaid\\Fonts\\",
    faces={note="LiberationSans-Bold.ttf",title="Manrope-SemiBold.ttf",body="Manrope-Medium.ttf",fallbackTitle="Inter_600SemiBold.ttf",fallback="Inter_400Regular.ttf",data="JetBrainsMonoNL-Regular.ttf"},
    size={heading=21,title=16,body=15,button=14,caption=12,data=12,code=13},
    roles={heading="title",title="title",body="body",button="title",caption="title",data="data",code="data"},
    icon={tab=20,person=18,marker=18,item=24,action=16},
    inset=6,
    -- Warm neutrals with one metal. Bronze marks the current place and the next step, nothing else.
    colors={
        base="181614",panel="201d1a",raised="2b2723",line="3b352f",charcoal="121110",
        alt="24211d",map="11100e",grid="1e1b18",
        you="ffda66",plate="0b0a09",
        pearl="f1eeea",quiet="bbb3aa",dim="aca399",amber="eba45c",accent="cd7f32",mint="78dfba",red="ff9f91",
        selected="38291c",active="45301d",forest="1a342b",primary="d98a3d",
        hover="37322c",pressed="171512",edge="070605",focus="f0b87a",ink="1a1109",
    },
    -- OXM defaults for clients without a class palette and for the offline lab.
    classes={
        WARRIOR="c69b6d",DRUID="ff7c0a",HUNTER="aad372",MAGE="3fc7eb",PALADIN="f48cba",
        PRIEST="ffffff",ROGUE="fff468",SHAMAN="0070dd",WARLOCK="8788ee",
    },
}
local c=T.colors
T.states={
    [c.selected]={hover="443221",pressed="2c2016",edge=c.focus},
    [c.active]={hover="563c23",pressed="352516",edge=c.accent},
    [c.forest]={hover="1f3d32",pressed="12281f",edge="348973"},
    [c.primary]={hover="e99b50",pressed="ca7e35",edge="f0b87a"},
}
A.theme=T
