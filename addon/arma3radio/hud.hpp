// On-screen radio badge (bottom right). Shown with "DR_hudLayer" cutRsc ["DR_Hud", "PLAIN", 0, false];
// fn_hud.sqf fills it in every client tick. Pictures come from tools\make_radio_ui.ps1 (hud_head, hud_row,
// sig_0..5). RscPicture / RscStructuredText / QUOTE are declared in radio_ui.hpp, which config.cpp includes
// first; declaring them twice is a "Member already defined" error.
//
//   [ row 4 ]   up to four people talking on our radios, clearest at the bottom:
//   [ row 3 ]   name ............ HH 2  [signal bars]
//   [ row 2 ]
//   [ row 1 ]
//   [ (o) TX  HH 1 ALPHA       NORMAL ]   header: status light, what we send on, voice level / intercom
//
// idc: 74401 header picture, 74402 light, 74403 header text, 74404 header right text,
//      row r (0..3): 7441r strip, 7442r name, 7443r channel, 7444r bars.

#define HUD_U (safezoneH * pixelW / pixelH)
#define HUD_X (safezoneX + safezoneW - HUD_U * 0.315)
#define HUD_Y (safezoneY + safezoneH * 0.80)
#define HUD_ROW(R, DY) \
    class Row##R: RscPicture { idc = 7441##R; text = "\arma3radio\ui\hud_row_ca.paa"; x = QUOTE(HUD_X); y = QUOTE(HUD_Y - safezoneH * DY); w = QUOTE(HUD_U * 0.30); h = QUOTE(safezoneH * 0.034); }; \
    class Name##R: DR_HudText { idc = 7442##R; x = QUOTE(HUD_X + HUD_U * 0.014); y = QUOTE(HUD_Y - safezoneH * DY + safezoneH * 0.0065); w = QUOTE(HUD_U * 0.17); h = QUOTE(safezoneH * 0.022); }; \
    class Chan##R: DR_HudText { idc = 7443##R; x = QUOTE(HUD_X + HUD_U * 0.17); y = QUOTE(HUD_Y - safezoneH * DY + safezoneH * 0.0075); w = QUOTE(HUD_U * 0.07); h = QUOTE(safezoneH * 0.022); class Attributes: Attributes { align = "right"; }; }; \
    class Bars##R: RscPicture { idc = 7444##R; text = "\arma3radio\ui\sig_0_ca.paa"; x = QUOTE(HUD_X + HUD_U * 0.248); y = QUOTE(HUD_Y - safezoneH * DY + safezoneH * 0.007); w = QUOTE(HUD_U * 0.04); h = QUOTE(safezoneH * 0.02); };

class DR_HudText: RscStructuredText {
    colorBackground[] = {0, 0, 0, 0};
    size = "safezoneH * 0.019";
    class Attributes {
        font = "EtelkaMonospacePro";
        color = "#d4ffcc";
        align = "left";
        valign = "middle";
        shadow = 0;
    };
};

// ---- Direction finder panel (fn_df), right side above the badge. Shown with "DR_dfLayer" cutRsc ["DR_Df", ...].
// idc: 74601 plate, 74602 ring, 74603 needle (ctrlSetAngle), 74604 title, 74605 bearing, 74606 bars, 74607 hint.
#define DF_X (safezoneX + safezoneW - HUD_U * 0.315)
#define DF_Y (safezoneY + safezoneH * 0.43)

class RscTitles {
    class DR_Hud {
        idd = -1;
        duration = 1e+011;  // stays until removed
        fadeIn = 0;
        fadeOut = 0;
        movingEnable = 0;
        onLoad = "uiNamespace setVariable ['DR_hud', _this select 0]";
        class Controls {
            HUD_ROW(0, 0.038)
            HUD_ROW(1, 0.076)
            HUD_ROW(2, 0.114)
            HUD_ROW(3, 0.152)
            class Head: RscPicture {
                idc = 74401;
                text = "\arma3radio\ui\hud_head_ca.paa";
                x = QUOTE(HUD_X); y = QUOTE(HUD_Y); w = QUOTE(HUD_U * 0.30); h = QUOTE(safezoneH * 0.055);
            };
            class Light: RscPicture {
                idc = 74402;
                text = "\A3\ui_f\data\map\markers\military\dot_CA.paa";
                colorText[] = {0.2, 0.3, 0.2, 1};
                x = QUOTE(HUD_X + HUD_U * 0.009); y = QUOTE(HUD_Y + safezoneH * 0.0106); w = QUOTE(HUD_U * 0.032); h = QUOTE(safezoneH * 0.032);
            };
            class HeadText: DR_HudText {
                idc = 74403;
                size = "safezoneH * 0.0195";
                x = QUOTE(HUD_X + HUD_U * 0.052); y = QUOTE(HUD_Y + safezoneH * 0.0145); w = QUOTE(HUD_U * 0.14); h = QUOTE(safezoneH * 0.026);
            };
            class HeadRight: DR_HudText {
                idc = 74404;
                size = "safezoneH * 0.016";
                x = QUOTE(HUD_X + HUD_U * 0.19); y = QUOTE(HUD_Y + safezoneH * 0.0185); w = QUOTE(HUD_U * 0.085); h = QUOTE(safezoneH * 0.02);
                class Attributes: Attributes { align = "right"; };
            };
        };
    };
    class DR_Df {
        idd = -1;
        duration = 1e+011;
        fadeIn = 0;
        fadeOut = 0;
        movingEnable = 0;
        onLoad = "uiNamespace setVariable ['DR_df', _this select 0]";
        class Controls {
            class Plate: RscPicture {
                idc = 74601;
                text = "#(argb,8,8,3)color(0.03,0.07,0.04,0.78)";
                x = QUOTE(DF_X); y = QUOTE(DF_Y); w = QUOTE(HUD_U * 0.30); h = QUOTE(safezoneH * 0.135);
            };
            class Ring: RscPicture {
                idc = 74602;
                text = "\arma3radio\ui\df_ring_ca.paa";
                colorText[] = {0.45, 0.75, 0.45, 0.6};
                x = QUOTE(DF_X + HUD_U * 0.012); y = QUOTE(DF_Y + safezoneH * 0.0125); w = QUOTE(HUD_U * 0.11); h = QUOTE(safezoneH * 0.11);
            };
            class Needle: RscPicture {
                idc = 74603;
                text = "\arma3radio\ui\df_needle_ca.paa";
                colorText[] = {0.55, 1, 0.55, 1};
                x = QUOTE(DF_X + HUD_U * 0.012); y = QUOTE(DF_Y + safezoneH * 0.0125); w = QUOTE(HUD_U * 0.11); h = QUOTE(safezoneH * 0.11);
            };
            class Title: DR_HudText {
                idc = 74604;
                size = "safezoneH * 0.017";
                x = QUOTE(DF_X + HUD_U * 0.13); y = QUOTE(DF_Y + safezoneH * 0.008); w = QUOTE(HUD_U * 0.165); h = QUOTE(safezoneH * 0.024);
            };
            class Bearing: DR_HudText {
                idc = 74605;
                size = "safezoneH * 0.034";
                x = QUOTE(DF_X + HUD_U * 0.13); y = QUOTE(DF_Y + safezoneH * 0.035); w = QUOTE(HUD_U * 0.165); h = QUOTE(safezoneH * 0.042);
            };
            class Bars: RscPicture {
                idc = 74606;
                text = "\arma3radio\ui\sig_0_ca.paa";
                x = QUOTE(DF_X + HUD_U * 0.245); y = QUOTE(DF_Y + safezoneH * 0.045); w = QUOTE(HUD_U * 0.045); h = QUOTE(safezoneH * 0.022);
            };
            class Hint: DR_HudText {
                idc = 74607;
                size = "safezoneH * 0.0145";
                x = QUOTE(DF_X + HUD_U * 0.13); y = QUOTE(DF_Y + safezoneH * 0.085); w = QUOTE(HUD_U * 0.165); h = QUOTE(safezoneH * 0.04);
            };
        };
    };
};

