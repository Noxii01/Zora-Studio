import 'package:flutter/material.dart';

import '../features/editing/tools/before_after_tool.dart';
import '../features/editing/tools/blur_privacy_tool.dart';
import '../features/editing/tools/carousel_maker_tool.dart';
import '../features/editing/tools/collage_tool.dart';
import '../features/editing/tools/color_reveal_tool.dart';
import '../features/editing/tools/exif_card_tool.dart';
import '../features/editing/tools/fit_batch_tool.dart';
import '../features/editing/tools/grid_planner_tool.dart';
import '../features/editing/tools/grid_split_tool.dart';
import '../features/editing/tools/panorama_tool.dart';
import '../features/editing/tools/photo_showcase_tool.dart';
import '../features/editing/tools/presets_tool.dart';
import '../features/editing/tools/pro_tone_tool.dart';
import '../features/editing/tools/storyboard_tool.dart';
import '../features/editing/tools/wall_art_tool.dart';
import '../features/editing/tools/watermark_tool.dart';
import '../features/planning/tools/day_ar_tool.dart';
import '../features/planning/tools/dof_table_tool.dart';
import '../features/planning/tools/dof_tool.dart';
import '../features/planning/tools/exposure_nd_tool.dart';
import '../features/planning/tools/focal_match_tool.dart';
import '../features/planning/tools/fov_tool.dart';
import '../features/planning/tools/hyperfocal_table_tool.dart';
import '../features/planning/tools/meteor_showers_tool.dart';
import '../features/planning/tools/milky_way_tool.dart';
import '../features/planning/tools/moon_tracker_tool.dart';
import '../features/planning/tools/night_ar_tool.dart';
import '../features/planning/tools/night_sky_map_tool.dart';
import '../features/planning/tools/shot_planner_tool.dart';
import '../features/planning/tools/spot_stars_tool.dart';
import '../features/planning/tools/star_trails_tool.dart';
import '../features/planning/tools/subject_distance_tool.dart';
import '../features/planning/tools/sun_tracker_tool.dart';
import '../features/planning/tools/timelapse_tool.dart';
import 'theme/app_theme.dart';

const String kEditing = 'Editing';
const String kPlanning = 'Planning';

class ToolInfo {
  final String id;
  final String title;
  final String desc;
  final IconData icon;
  final String category;
  final String group;
  final Color accent;
  final WidgetBuilder builder;

  const ToolInfo({
    required this.id,
    required this.title,
    required this.desc,
    required this.icon,
    required this.category,
    required this.group,
    required this.accent,
    required this.builder,
  });
}

/// Single source of truth for all 34 tools (16 Editing + 18 Planning).
final List<ToolInfo> allTools = [
  // ======================================================================
  // EDITING — 16 tools
  // ======================================================================
  // ---- Tone & Colour
  ToolInfo(
    id: 'pro_tone',
    title: 'Pro Tone Editor',
    desc: 'Exposure, white balance, tone curve, 8-channel HSL, local masks, vignette, grain and 4K export.',
    icon: Icons.tune_rounded,
    category: kEditing,
    group: 'Tone & Colour',
    accent: AppColors.amber,
    builder: (_) => const ProToneTool(),
  ),
  ToolInfo(
    id: 'presets',
    title: 'Film Presets',
    desc: '49 curated looks across Golden Hour, Blue Hour, Autumn, Alpine, Coastal, Film and Monochrome.',
    icon: Icons.auto_awesome_rounded,
    category: kEditing,
    group: 'Tone & Colour',
    accent: AppColors.amber,
    builder: (_) => const PresetsTool(),
  ),
  ToolInfo(
    id: 'color_reveal',
    title: 'Colour Reveal',
    desc: 'B&W-to-colour transitions in 13 reveal styles with gallery, Polaroid and editorial frames.',
    icon: Icons.colorize_rounded,
    category: kEditing,
    group: 'Tone & Colour',
    accent: AppColors.amber,
    builder: (_) => const ColorRevealTool(),
  ),
  // ---- Compositions
  ToolInfo(
    id: 'carousel_maker',
    title: 'Carousel Maker',
    desc: 'Seamless 2–6 slide panoramas, 3×3 grid covers, cinematic letterbox frames and wall mockups.',
    icon: Icons.view_carousel_rounded,
    category: kEditing,
    group: 'Compositions & Layouts',
    accent: AppColors.cyan,
    builder: (_) => const CarouselMakerTool(),
  ),
  ToolInfo(
    id: 'panorama',
    title: 'Panorama Builder',
    desc: 'Stitch 2–6 photos into a wide panorama with feathered overlap and an animated pan preview.',
    icon: Icons.panorama_wide_angle_rounded,
    category: kEditing,
    group: 'Compositions & Layouts',
    accent: AppColors.cyan,
    builder: (_) => const PanoramaTool(),
  ),
  ToolInfo(
    id: 'collage',
    title: 'Collage Studio',
    desc: '24 vector layouts with adjustable gaps, rounded corners, background colours and per-cell zoom & pan.',
    icon: Icons.dashboard_customize_rounded,
    category: kEditing,
    group: 'Compositions & Layouts',
    accent: AppColors.cyan,
    builder: (_) => const CollageTool(),
  ),
  // ---- Presentation
  ToolInfo(
    id: 'exif_card',
    title: 'EXIF Card Studio',
    desc: 'Read camera metadata from your photo and design shareable cards in four editorial styles.',
    icon: Icons.photo_camera_back_rounded,
    category: kEditing,
    group: 'Presentation & Print',
    accent: AppColors.violet,
    builder: (_) => const ExifCardTool(),
  ),
  ToolInfo(
    id: 'wall_art',
    title: 'Wall Art & Frames',
    desc: 'Preview prints in eight rooms with frame finishes, matboards, print sizes and captions.',
    icon: Icons.chair_rounded,
    category: kEditing,
    group: 'Presentation & Print',
    accent: AppColors.violet,
    builder: (_) => const WallArtTool(),
  ),
  ToolInfo(
    id: 'watermark',
    title: 'Watermark Studio',
    desc: 'Text or logo signatures with fonts, opacity, backdrops, 9 anchors, saved templates and batch export.',
    icon: Icons.branding_watermark_outlined,
    category: kEditing,
    group: 'Presentation & Print',
    accent: AppColors.violet,
    builder: (_) => const WatermarkTool(),
  ),
  ToolInfo(
    id: 'blur_privacy',
    title: 'Blur & Privacy',
    desc: 'Hide faces, screens and plates with draggable blur, real mosaic, solid or frosted regions.',
    icon: Icons.shield_outlined,
    category: kEditing,
    group: 'Presentation & Print',
    accent: AppColors.violet,
    builder: (_) => const BlurPrivacyTool(),
  ),
  ToolInfo(
    id: 'fit_batch',
    title: 'Fit & Resize Batch',
    desc: 'Batch-fit photos to 13 platform sizes — cover-crop or padded contain with a chosen background.',
    icon: Icons.aspect_ratio_rounded,
    category: kEditing,
    group: 'Presentation & Print',
    accent: AppColors.violet,
    builder: (_) => const FitBatchTool(),
  ),
  // ---- Standalone entries that append to the groups above (registry order
  //      is preserved for every group).
  ToolInfo(
    id: 'before_after',
    title: 'Before / After',
    desc: 'Draggable wipe comparison of original vs preset grade with labels, circle peek and soft fade.',
    icon: Icons.compare_rounded,
    category: kEditing,
    group: 'Tone & Colour',
    accent: AppColors.amber,
    builder: (_) => const BeforeAfterTool(),
  ),
  ToolInfo(
    id: 'grid_split',
    title: 'Grid Splitter',
    desc: 'Slice one photo into 3×1 to 3×4 seamless tiles in 1:1 or 4:5 with optional numbered badges.',
    icon: Icons.grid_view_rounded,
    category: kEditing,
    group: 'Compositions & Layouts',
    accent: AppColors.cyan,
    builder: (_) => const GridSplitTool(),
  ),
  ToolInfo(
    id: 'grid_planner',
    title: 'Grid Planner',
    desc: 'Plan your profile feed: swap and move tiles, auto-slice screenshots and keep drafts on device.',
    icon: Icons.dashboard_rounded,
    category: kEditing,
    group: 'Compositions & Layouts',
    accent: AppColors.cyan,
    builder: (_) => const GridPlannerTool(),
  ),
  ToolInfo(
    id: 'storyboard',
    title: 'Storyboard',
    desc: 'Shot-by-shot planning cards with reference frames, durations, reordering and a printable sheet.',
    icon: Icons.movie_filter_outlined,
    category: kEditing,
    group: 'Stories & Motion',
    accent: AppColors.pink,
    builder: (_) => const StoryboardTool(),
  ),
  ToolInfo(
    id: 'photo_showcase',
    title: 'Photo Showcase',
    desc: 'Ken Burns zooms, pans and tilts with looping preview, title overlay and poster-frame export.',
    icon: Icons.play_circle_outline_rounded,
    category: kEditing,
    group: 'Stories & Motion',
    accent: AppColors.pink,
    builder: (_) => const PhotoShowcaseTool(),
  ),
  // ======================================================================
  // PLANNING — 18 tools
  // ======================================================================
  // ---- Light & Exposure
  ToolInfo(
    id: 'exposure_nd',
    title: 'Exposure & ND',
    desc: 'EV solver for shutter, aperture or ISO plus ND filter calculator and long-exposure timer.',
    icon: Icons.exposure_rounded,
    category: kPlanning,
    group: 'Light & Exposure',
    accent: AppColors.amber,
    builder: (_) => const ExposureNdTool(),
  ),
  ToolInfo(
    id: 'spot_stars',
    title: 'Spot Stars',
    desc: 'NPF, 500, 300 and 250 rules for pin-sharp stars without star trails.',
    icon: Icons.auto_awesome_rounded,
    category: kPlanning,
    group: 'Light & Exposure',
    accent: AppColors.amber,
    builder: (_) => const SpotStarsTool(),
  ),
  ToolInfo(
    id: 'star_trails',
    title: 'Star Trails',
    desc: 'Plan total frames, shooting time and the star trail arc for long shutter stacks.',
    icon: Icons.nights_stay_rounded,
    category: kPlanning,
    group: 'Light & Exposure',
    accent: AppColors.amber,
    builder: (_) => const StarTrailsTool(),
  ),
  ToolInfo(
    id: 'timelapse',
    title: 'Timelapse',
    desc: 'Solve interval, clip length, shooting duration or total shots and storage needs.',
    icon: Icons.timelapse_rounded,
    category: kPlanning,
    group: 'Light & Exposure',
    accent: AppColors.amber,
    builder: (_) => const TimelapseTool(),
  ),
  // ---- Optics
  ToolInfo(
    id: 'dof',
    title: 'Depth of Field',
    desc: 'Near and far focus limits, hyperfocal distance and the blur split in front / behind.',
    icon: Icons.center_focus_strong_rounded,
    category: kPlanning,
    group: 'Optics & Focus',
    accent: AppColors.cyan,
    builder: (_) => const DofTool(),
  ),
  ToolInfo(
    id: 'dof_table',
    title: 'DOF Table',
    desc: 'Depth-of-field table for every standard focus distance at your lens settings.',
    icon: Icons.table_chart_rounded,
    category: kPlanning,
    group: 'Optics & Focus',
    accent: AppColors.cyan,
    builder: (_) => const DofTableTool(),
  ),
  ToolInfo(
    id: 'hyperfocal_table',
    title: 'Hyperfocal Table',
    desc: '14–200 mm focal lengths across f/1.4–f/22 with a colour-coded distance grid.',
    icon: Icons.grid_on_rounded,
    category: kPlanning,
    group: 'Optics & Focus',
    accent: AppColors.cyan,
    builder: (_) => const HyperfocalTableTool(),
  ),
  ToolInfo(
    id: 'fov',
    title: 'Field of View',
    desc: 'Horizontal, vertical and diagonal angles plus scene coverage at any distance.',
    icon: Icons.crop_free_rounded,
    category: kPlanning,
    group: 'Optics & Focus',
    accent: AppColors.cyan,
    builder: (_) => const FovTool(),
  ),
  ToolInfo(
    id: 'subject_distance',
    title: 'Subject Distance',
    desc: 'How far to stand so a person or object fills the frame at your focal length.',
    icon: Icons.social_distance_rounded,
    category: kPlanning,
    group: 'Optics & Focus',
    accent: AppColors.cyan,
    builder: (_) => const SubjectDistanceTool(),
  ),
  ToolInfo(
    id: 'focal_match',
    title: 'Focal Match',
    desc: 'Equivalent focal length and aperture across camera sensor formats.',
    icon: Icons.compare_arrows_rounded,
    category: kPlanning,
    group: 'Optics & Focus',
    accent: AppColors.cyan,
    builder: (_) => const FocalMatchTool(),
  ),
  // ---- Sky
  ToolInfo(
    id: 'sun_tracker',
    title: 'Sun Tracker',
    desc: 'Sunrise, sunset, golden and blue hour, twilight windows and a live sun dial.',
    icon: Icons.wb_sunny_rounded,
    category: kPlanning,
    group: 'Sky & Stars',
    accent: AppColors.violet,
    builder: (_) => const SunTrackerTool(),
  ),
  ToolInfo(
    id: 'moon_tracker',
    title: 'Moon & Supermoon',
    desc: 'Moonrise, moonset, transit, illumination, distance and a tappable lunar calendar.',
    icon: Icons.nightlight_round,
    category: kPlanning,
    group: 'Sky & Stars',
    accent: AppColors.violet,
    builder: (_) => const MoonTrackerTool(),
  ),
  ToolInfo(
    id: 'milky_way',
    title: 'Milky Way Planner',
    desc: 'Galactic core transit, darkness window, quality rating and panorama frame math.',
    icon: Icons.blur_on_rounded,
    category: kPlanning,
    group: 'Sky & Stars',
    accent: AppColors.violet,
    builder: (_) => const MilkyWayTool(),
  ),
  ToolInfo(
    id: 'night_sky_map',
    title: 'Night Sky Map',
    desc: 'Interactive 360° star chart with constellations, Milky Way band, planets and Messier objects.',
    icon: Icons.public_rounded,
    category: kPlanning,
    group: 'Sky & Stars',
    accent: AppColors.violet,
    builder: (_) => const NightSkyMapTool(),
  ),
  ToolInfo(
    id: 'meteor_showers',
    title: 'Meteor Showers',
    desc: 'Annual shower calendar ranked by moon phase, radiant altitude and expected rate.',
    icon: Icons.flare_rounded,
    category: kPlanning,
    group: 'Sky & Stars',
    accent: AppColors.violet,
    builder: (_) => const MeteorShowersTool(),
  ),
  // ---- In the field
  ToolInfo(
    id: 'shot_planner',
    title: 'Shot Planner',
    desc: 'Map your subject bearing with sun, moon and galactic-core azimuth rays and eclipse dates.',
    icon: Icons.map_rounded,
    category: kPlanning,
    group: 'In the Field',
    accent: AppColors.green,
    builder: (_) => const ShotPlannerTool(),
  ),
  ToolInfo(
    id: 'day_ar',
    title: 'Day AR',
    desc: 'Augmented-reality sun path, golden hour countdown and shadow direction finder.',
    icon: Icons.wb_twilight_rounded,
    category: kPlanning,
    group: 'In the Field',
    accent: AppColors.green,
    builder: (_) => const DayArTool(),
  ),
  ToolInfo(
    id: 'night_ar',
    title: 'Night AR',
    desc: 'Point your phone at the sky to find the Milky Way core, constellations and planets.',
    icon: Icons.visibility_rounded,
    category: kPlanning,
    group: 'In the Field',
    accent: AppColors.green,
    builder: (_) => const NightArTool(),
  ),
];

List<ToolInfo> toolsInCategory(String category) => allTools.where((t) => t.category == category).toList();

ToolInfo? toolById(String id) {
  for (final t in allTools) {
    if (t.id == id) return t;
  }
  return null;
}

/// Groups tools of a category preserving first-appearance order.
List<MapEntry<String, List<ToolInfo>>> groupedTools(String category) {
  final out = <MapEntry<String, List<ToolInfo>>>[];
  for (final t in toolsInCategory(category)) {
    final idx = out.indexWhere((e) => e.key == t.group);
    if (idx < 0) {
      out.add(MapEntry(t.group, [t]));
    } else {
      out[idx].value.add(t);
    }
  }
  return out;
}
