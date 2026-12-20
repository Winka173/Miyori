param(
  [string[]]$Only = @(),
  [ValidatePattern('^[a-z0-9-]*$')][string]$Revision = '',
  [string]$Notes = ''
)

# Draw 3x3 sheets with the same Codex image tool as batch_action.ps1.
# Keep approved input sheets so motion_frames.py can reproduce the exports.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\find_codex.ps1"
$codex = Find-Codex
$d = if ($env:MIYORI_ART_WORK) { $env:MIYORI_ART_WORK } else { Join-Path $PSScriptRoot '..\..\build\chibi-art' }
if (!(Test-Path -LiteralPath (Join-Path $d 'anchor9-an-stand.png')) -or
    !(Test-Path -LiteralPath (Join-Path $d 'anchor9-minh-stand.png'))) {
  python -B "$PSScriptRoot\motion_frames.py" --templates
  if ($LASTEXITCODE) { throw 'Could not make the motion anchor templates.' }
}
$d = (Resolve-Path -LiteralPath $d).Path

$stand = 'Exact front-facing upright stand from Image 1. Arms relaxed down, feet parallel and flat.'
$side = 'Full 90-degree right profile. One visible eye facing right, nose and toes point right. Feet at rest; arms relaxed down.'
$moves = [ordered]@{
  'walk-side' = @(
    'Right profile throughout cells 1-8. Show a continuous walk on the spot with a slight head and pelvis bob. Alternate anatomical near and far limbs in the two step halves. Change the overlap and layering of the near and far limbs.',
    @('First CONTACT: near heel forward and touching, rear far toe touching; far hand forward, near hand back.',
      'DOWN: weight sinks onto the flat near foot, near knee flexes, far toe peels off; arms swing toward centre.',
      'PASSING: near leg supports under hip, lifted far foot passes at the knee; arms beside body.',
      'UP: near heel rises, far leg reaches forward, near hand swings forward.',
      'Second CONTACT: far heel forward and touching, rear near toe touching; near hand forward, far hand back.',
      'DOWN: weight sinks onto the flat far foot, far knee flexes, near toe peels off; arms swing toward centre.',
      'PASSING: far leg supports under hip, lifted near foot passes at the knee; arms beside body.',
      'UP: far heel rises, near leg reaches forward, far hand swings forward.', $stand))
  'turn' = @(
    'Draw true three-dimensional changes in viewpoint at each angle (overlap of eyes, cheeks, arms and legs), with both feet grounded. Keep the proportions, scale, palette and expression consistent.',
    @($stand, 'Yaw 25 degrees toward screen right, both eyes still visible, narrow the far cheek and shoulder.',
      'Yaw 60 degrees right, far eye almost disappears behind nose, feet pivot toward screen right.', $side,
      $side, $side, $side, $side, $stand))
  'jump' = @(
    'Draw the first nine poses of a front-view vertical jump. No rotation or change of camera scale. You may lower and lift the body within each cell. The root and baseline match Image 2.',
    @('Small anticipation crouch with knees bending, arms starting to swing behind body and feet down.',
      'Deepest anticipation crouch, legs bent, hips low, arms back, shoes firmly down.',
      'Push-off with knees extending, heels raised and toes touching the floor, arms swinging upward.',
      'Rising, arms high above shoulders and feet just clear of floor, legs extended.',
      'Apex with arms lifted, feet clearly off floor, knees bending under body.',
      'Beginning to fall, knees tucked, forearms lowered out to the sides.',
      'Falling just above floor, both legs reaching down and arms slightly out to balance.',
      'Landing compression, both soles touching, knees deeply bent, hips low and arms sweeping low.',
      'Recover from low landing, knees part-straightened, shoulders and arms near neutral.'))
  'jump-end' = @(
    'Draw front-facing recovery drawings for the end of a small jump. Keep the same model and grounded feet.',
    @($stand, 'Knees part straightened, arms near neutral.', $stand, $stand, $stand, $stand, $stand, $stand, $stand))
  'lean-left' = @(
    'Draw planted full-body weight transfer to the LEFT of the image. Both shoes stay planted and in the same place. The head and shoulders tilt left over the loaded leg, while the pelvis counterbalances and the free arm at IMAGE RIGHT rises. Look straight at the camera. Preserve the face and clothing precisely.',
    @($stand, 'Weight begins to shift left; right hand slightly lifts.',
      'Torso more inclined left, head following, right arm opening for balance, knees soft.',
      'Full left lean, left knee loaded, head tilts toward left shoulder, right arm lifted for balance.',
      'Unwind halfway to centre, right hand lowers and torso straightens.',
      'Almost neutral, small residual left lean, arms close to sides.', $stand, $stand, $stand))
  'lean-right' = @(
    'Draw planted full-body weight transfer to the RIGHT of the image. Both shoes stay planted and in the same place. The head and shoulders tilt right over the loaded leg, while the pelvis counterbalances and the free arm at IMAGE LEFT rises. Look straight at the camera. Preserve the face and clothing precisely.',
    @($stand, 'Weight begins to shift right; left hand slightly lifts.',
      'Torso more inclined right, head following, left arm opening for balance, knees soft.',
      'Full right lean, right knee loaded, head tilts toward right shoulder, left arm lifted for balance.',
      'Unwind halfway to centre, left hand lowers and torso straightens.',
      'Almost neutral, small residual right lean, arms close to sides.', $stand, $stand, $stand))
  'head-tilt' = @(
    'A tiny curious head-only tilt toward IMAGE RIGHT, then back. Copy the identical torso, clothing, arms, stance and soles into every drawing. Maintain a front camera-facing expression. Bend the neck and redraw jaw and hair naturally as the head inclines. Motion only above neckline; long hair ends can respond slightly.',
    @($stand, 'Head inclines 4 degrees toward right shoulder.', 'Head inclines 9 degrees toward right shoulder.',
      'Head inclines 13 degrees toward right shoulder, maximum tilt.', 'Head returns halfway to vertical.',
      'Head virtually vertical again.', $stand, $stand, $stand))
  'settle' = @(
    'Draw the rightward stopping action of the walk. Keep the feet on the same floor line, then ease the weight into a relaxed front-facing stand.',
    @('Full 90-degree right profile: last step, lead heel touching and back toe just lifting.',
      'Brace on the forward foot, knee bent, both arms slightly out for balance, torso beginning to come round toward camera.',
      'Feet draw together, knees nearly straight, arms drop and face almost front; residual hair follow-through.',
      $stand, $stand, $stand, $stand, $stand, $stand))
}

$style = Get-Content -Raw -Encoding UTF8 "$PSScriptRoot\style.txt"
Push-Location -LiteralPath $d
try {
  foreach ($move in $moves.Keys) {
    foreach ($who in @('an', 'minh')) {
      $name = "$who-$move"
      $outputName = if ($Revision) { "$name-$Revision" } else { $name }
      if (($Only.Count -and $name -notin $Only) -or (Test-Path -LiteralPath "sheet9-motion-$outputName.png")) { continue }
      $action, $poses = $moves[$move]
      $list = ($poses | ForEach-Object -Begin { $i = 1 } -Process { "Cell ${i}: $_"; $i++ }) -join "`n"
      $prompt = @"
Use your built-in image generation tool to draw exactly one painted chibi animation sheet. Output a portrait 2:3 image with a precise 3x3 layout, nine equally spaced full-body drawings in row-major reading order. Reply with the generated image's absolute PNG path only. No shell commands or post-processing are needed.

Image 1 is the exact reference for $who, the same character in every drawing. Copy the particular haircut, eye and face shapes, smile, outline weight, cel-shading, default outfit, shoes and colors from that character. Image 2 is a layout template: reproduce the camera distance, foot baseline, scale and root placement; it illustrates the layout and neutral proportions, not the action. Independently draw the anatomy for each pose. At all times there are only two arms and two legs, with natural occlusion. Keep each figure entirely inside its own cell with padding and never draw anything between the figures. The nine little figures share an anatomical scale even when they crouch, tilt, turn in profile or lift off. Hair and clothing follow the action subtly without changing design. A solid pure white #FFFFFF background, with no shadows, grid, dividers, lettering, numbers, props or effects. The anchor reference is authoritative for the actual style, colors and proportions. Style notes: $style

$action
$list
$Notes
"@
      $log = "draw-$outputName.log"
      $ErrorActionPreference = 'Continue'
      try {
        & $codex exec --skip-git-repo-check --image "$d\master-$who-stand.png" "$d\anchor9-$who-stand.png" -- $prompt 2>&1 | Out-File -LiteralPath $log -Encoding utf8 -Width 4096
      } finally {
        $ErrorActionPreference = 'Stop'
      }
      $output = Get-Content -Raw -LiteralPath $log
      $matches = [regex]::Matches($output, '[A-Za-z]:[\\/][^\s''"]*?[\\/]\.codex[\\/]generated_images[\\/][^\s''"]+?\.png')
      $saved = $matches | Where-Object { Test-Path -LiteralPath $_.Value } | Select-Object -Last 1
      if ($saved) {
        Copy-Item -LiteralPath $saved.Value -Destination "sheet9-motion-$outputName.png"
        "OK $outputName"
      } else {
        Write-Warning "No saved image for $outputName. See $d\$log."
      }
    }
  }
} finally {
  Pop-Location
}
