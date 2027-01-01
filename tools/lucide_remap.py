import pathlib, re
root=pathlib.Path.home()/"workspace/fitfreaker-native/lib"
# Material -> Lucide (prototype lucide-react names, camelCase)
m={
'check':'check','chevron_right':'chevronRight','chevron_left':'chevronLeft','keyboard_arrow_down':'chevronDown','keyboard_arrow_up':'chevronUp',
'auto_awesome_outlined':'sparkles','auto_awesome':'sparkles','fitness_center':'dumbbell','videocam_outlined':'video','videocam_off':'videoOff','videocam':'video',
'delete_outline':'trash2','delete':'trash2','chat_bubble_outline':'messageCircle','chat_bubble':'messageCircle','edit_outlined':'pencil','edit':'pencil',
'eco_outlined':'leaf','eco':'leaf','close':'x','call_outlined':'phone','call':'phone','call_end':'phoneOff','play_arrow':'play','play_arrow_outlined':'play',
'people_outline':'users','people':'users','person_outline':'user','person':'user','star':'star','star_border':'star','star_outline':'star',
'place_outlined':'mapPin','place':'mapPin','location_on_outlined':'mapPin','photo_camera_outlined':'camera','photo_camera':'camera','camera_alt_outlined':'camera',
'calendar_month_outlined':'calendarDays','calendar_today_outlined':'calendarDays','event_available_outlined':'calendarCheck','event_outlined':'calendarDays',
'image_outlined':'image','photo_library_outlined':'image','add_photo_alternate_outlined':'imagePlus','notifications_none':'bell','notifications_outlined':'bell','notifications':'bell',
'lock_outline':'lock','lock':'lock','add':'plus','remove':'minus','search':'search','restaurant_menu':'salad','restaurant_outlined':'salad','restaurant':'salad',
'monitor_heart_outlined':'heartPulse','favorite_border':'heart','favorite_outline':'heart','favorite':'heart','check_circle_outline':'circleCheck','check_circle':'circleCheck',
'volume_up_outlined':'volume2','volume_up':'volume2','volume_off_outlined':'volumeX','volume_off':'volumeX','verified_user_outlined':'shieldCheck','verified_outlined':'badgeCheck','verified':'badgeCheck',
'pause':'pause','local_fire_department_outlined':'flame','local_fire_department':'flame','bolt':'zap','assignment_outlined':'clipboardList','assignment':'clipboardList',
'water_drop_outlined':'droplets','water_drop':'droplets','trending_up':'trendingUp','trending_down':'trendingDown','logout':'logOut','headphones_outlined':'headphones','headphones':'headphones',
'arrow_forward':'arrowRight','arrow_back':'arrowLeft','arrow_upward':'arrowUp','north_east':'arrowUpRight','account_balance_wallet_outlined':'wallet','wallet_outlined':'wallet',
'workspace_premium_outlined':'crown','visibility_outlined':'eye','visibility':'eye','visibility_off_outlined':'eyeOff','visibility_off':'eyeOff','unfold_less':'minimize2',
'tune':'slidersHorizontal','support_agent_outlined':'lifeBuoy','send':'send','science_outlined':'flaskConical','schedule_outlined':'clock','schedule':'clock','refresh':'refreshCw',
'psychology_outlined':'brain','mic_off':'micOff','mic':'mic','home_outlined':'home','home':'home','more_horiz':'ellipsis','more_vert':'ellipsisVertical',
'upload_file_outlined':'fileUp','description_outlined':'fileText','download_outlined':'download','download':'download','share_outlined':'share2','share':'share2',
'info_outline':'info','info':'info','warning_amber_outlined':'triangleAlert','warning_outlined':'triangleAlert','medical_services_outlined':'stethoscope',
'medication_outlined':'pill','pill':'pill','scale_outlined':'scale','history':'history','bar_chart_outlined':'chartColumn','bar_chart':'chartColumn',
'track_changes_outlined':'target','target':'target','radio_button_unchecked':'circle','play_circle_outline':'circlePlay','help_outline':'circleHelp','help':'circleHelp',
'crop':'crop','rotate_right':'rotateCw','navigation_outlined':'navigation','navigation':'navigation','currency_rupee':'indianRupee','attach_money':'indianRupee',
'bedtime_outlined':'moon','nightlight_outlined':'moon','timer_outlined':'timer','timer':'timer','directions_run':'activity','activity':'activity',
'groups_outlined':'users','group_outlined':'users','chef':'chefHat','lunch_dining_outlined':'salad','egg_outlined':'egg','apple':'apple',
'settings_outlined':'settings','settings':'settings','shield_outlined':'shield','security_outlined':'shieldCheck','phone_outlined':'phone',
'video_call_outlined':'video','forum_outlined':'messageCircle','mark_chat_unread_outlined':'messageCircle','smart_toy_outlined':'sparkles',
'wb_sunny_outlined':'sun','dark_mode_outlined':'moon','light_mode_outlined':'sun','checklist_outlined':'listChecks','list_alt_outlined':'clipboardList',
'event_note_outlined':'calendarDays','date_range_outlined':'calendarDays','access_time':'clock','alarm_outlined':'alarmClock',
'paid_outlined':'wallet','payments_outlined':'wallet','receipt_long_outlined':'receipt','receipt_outlined':'receipt',
'storefront_outlined':'store','business_outlined':'building2','school_outlined':'graduationCap','work_outline':'briefcase',
'language_outlined':'globe','public':'globe','link':'link','open_in_new':'externalLink','content_copy':'copy','save_outlined':'save',
'filter_list':'listFilter','sort':'arrowDownWideNarrow','swap_vert':'arrowUpDown','expand_more':'chevronDown','expand_less':'chevronUp',
'keyboard_arrow_right':'chevronRight','keyboard_arrow_left':'chevronLeft','arrow_drop_down':'chevronDown',
'thumb_up_outlined':'thumbsUp','thumb_down_outlined':'thumbsDown','comment_outlined':'messageCircle','rate_review_outlined':'star',
'emoji_events_outlined':'trophy','military_tech_outlined':'medal','leaderboard_outlined':'chartColumn','insights_outlined':'trendingUp',
'self_improvement':'leaf','spa_outlined':'leaf','health_and_safety_outlined':'heartPulse','healing_outlined':'heartPulse',
'monitor_weight_outlined':'scale','straighten_outlined':'ruler','height':'ruler','bloodtype_outlined':'droplets','vaccines_outlined':'syringe',
'local_hospital_outlined':'hospital','emergency_outlined':'siren','report_outlined':'triangleAlert','error_outline':'circleAlert',
'cancel_outlined':'circleX','block':'ban','do_not_disturb_outlined':'ban','visibility_off':'eyeOff',
'account_circle_outlined':'circleUserRound','account_circle':'circleUserRound','manage_accounts_outlined':'userCog',
'person_add_outlined':'userPlus','person_remove_outlined':'userMinus','how_to_reg_outlined':'userCheck','badge_outlined':'badge',
'admin_panel_settings_outlined':'shieldCheck','key_outlined':'keyRound','password':'keyRound','pin_outlined':'pin',
'location_city_outlined':'building2','map_outlined':'map','explore_outlined':'compass','my_location_outlined':'locateFixed',
'directions_walk':'footprints','directions_bike':'bike','pool_outlined':'waves','sports_gymnastics':'dumbbell','sports_martial_arts':'swords',
}
unmapped={}
for f in root.rglob('*.dart'):
    s=f.read_text()
    orig=s
    def repl(mm):
        name=mm.group(1)
        if name in m: return 'LucideIcons.'+m[name]
        unmapped.setdefault(name,[]).append(str(f)); return mm.group(0)
    s=re.sub(r'Icons\.([a-z0-9_]+)',repl,s)
    if s!=orig and 'lucide_icons_flutter' not in s:
        # insert after first import
        s=re.sub(r"(import [^\n]+;\n)",r"\1import 'package:lucide_icons_flutter/lucide_icons.dart';\n",s,count=1)
    if s!=orig: f.write_text(s); print(f)
print('UNMAPPED',unmapped)
