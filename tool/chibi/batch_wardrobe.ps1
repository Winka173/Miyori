param([string[]]$only = @())
# Runs every wardrobe Codex job, four at a time. Skips sheets that exist.
$d = if ($env:MIYORI_ART_WORK) { $env:MIYORI_ART_WORK } else { Join-Path $PSScriptRoot '..\..\build\chibi-art' }
New-Item -ItemType Directory -Force $d | Out-Null
$jobs = [ordered]@{
  'acc-hats1'  = @('acc', 'a knitted pink beanie with a pompom; a mint bucket hat; a red beret; a blue baseball cap seen from the front; a straw sun hat with a pink ribbon; a small golden crown with pink gems; a flower crown of pink and white daisies; a white bunny-ears headband; a black cat-ears headband with pink inner ears')
  'acc-hats2'  = @('acc', 'a round brown bear-ears headband; a red Santa hat with white trim; a purple witch hat with a star; a striped party cone hat with a pompom; a white chef toque; a navy graduation cap with a gold tassel; pastel pink over-ear headphones with a band; a big red polka-dot hair bow; a small silver tiara with a heart gem')
  'acc-hats3'  = @('acc', 'a green frog bucket hat with two round eyes on top; a strawberry hat (red with seeds and green leaf top); a golden halo ring; small red devil horns on a headband; a tiny green sprout with two leaves on a hair clip; a big yellow sunflower hair clip; a lavender knitted beret with a pearl; a white sailor hat; a yellow chick sitting on a nest hat')
  'acc-face'   = @('acc', 'round thin gold glasses; black square glasses; pink heart-shaped sunglasses; yellow star-shaped sunglasses; dark aviator sunglasses; big round red nerd glasses; white cat-eye glasses with pink tips; a pair of pink cheek heart stickers (two small hearts side by side); a white medical face mask with a small pink heart')
  'acc-neck'   = @('acc', 'a red knitted scarf wrapped around a neck opening (no neck), ends hanging in front; a mint and white striped scarf; a red bow tie; a pearl necklace; a thin gold necklace with a pink heart pendant; a blue paisley bandana tied as a neckerchief; a Hawaiian flower lei of pink and yellow flowers; a big pastel pink collar bow; a red collar with a small gold bell')
  'acc-world'  = @('acc', 'a Vietnamese non la conical palm-leaf hat with a thin pink chin ribbon; a Japanese kanzashi hairpin with dangling pink cherry blossoms; a big red hibiscus flower hair clip; a red and green tartan tam o''shanter beret with a red pompom; a red fez with a black tassel; a Peruvian chullo knitted hat with ear flaps, tassels and a colourful zigzag pattern; a green Alpine felt hat with a small feather; a headband of big colourful paper flowers (pink, orange, yellow); a straw boater hat with a navy ribbon')
  'acc-outing' = @('acc', 'a white sun visor cap with a pink brim; a red terry sweatband headband; fluffy white earmuffs on a pink band; a yellow rain hat (sou''wester); a brown cowboy hat; a blue trapper hat with fur ear flaps; a red paisley bandana tied as a headband; a camping headlamp on a black elastic band; ski goggles with orange mirrored lenses pushed up as worn on a forehead')
  'acc-face2'  = @('acc', 'blue ski goggles with a strap; a snorkel diving mask with a yellow snorkel tube; small round retro sunglasses with orange tinted lenses; sporty wraparound sunglasses with blue mirrored lenses; a purple and gold Venetian masquerade eye mask with open eye holes; black pixel-art style cool sunglasses; two small rainbow face-paint drawings side by side (one for each cheek); a small pink adhesive bandage for the nose; two small yellow star stickers side by side (one under each eye)')
  'acc-neck2'  = @('acc', 'a small instant camera hanging on a strap loop (as worn around a neck); a festival lanyard loop with a heart badge; a gold medal on a red and white ribbon loop; a necklace loop of small white seashells; a green jade pendant on a red cord loop; a garland loop of orange and yellow marigold flowers; a red and green tartan scarf wrapped around a neck opening (no neck), ends hanging in front; small black binoculars hanging on a strap loop; a white sports towel draped around a neck opening (no neck)')
  'acc-hats4'  = @('acc', 'a blue sleeping nightcap with a yellow star pompom; a white bridal veil with a pearl comb; a black pirate tricorn hat with a white heart; a tiny black top hat with a red ribbon, tilted; a pink sleep eye mask pushed up as worn on a forehead; a golden laurel wreath; a white unicorn horn headband with a rainbow mane; a brown reindeer antlers headband with a red bow; a black and white panda ears headband')
  'acc-face3'  = @('acc', 'a pink sleep eye mask with closed eyes printed on it, with a strap; a small curly black moustache; a round red clown nose; two small patches of freckles side by side (one for each cheek); cat whisker face paint (three thin dark lines on each side, two groups side by side); three small white and gold sparkle stickers in a row; two big soft pink blush ovals side by side; two crossed pink adhesive bandages; a white virtual reality headset with a strap')
  'acc-neck3'  = @('acc', 'a doctor''s stethoscope loop as worn around a neck; a blue necktie with a knot; a fluffy pink feather boa loop; a silver whistle on a red cord loop; a pink rose corsage with ribbon; a thin gold chain loop with a small paw-print pendant; a red and green knitted Christmas scarf with white snowflakes wrapped around a neck opening (no neck); a thin gold chain loop with a green four-leaf clover pendant; a thin gold chain loop with a small gold star pendant')
}
$costumes = [ordered]@{
  'hoodie'   = @('a mint green hoodie with a white drawstring and pocket, blue jeans, white sneakers', 'a lavender hoodie with a white drawstring, a short pleated navy skirt, white sneakers')
  'winter'   = @('a red puffer jacket, dark grey trousers, brown boots', 'a long red wool coat with big white buttons, white tights, brown boots')
  'pajamas'  = @('blue pajamas with small yellow stars, slippers', 'pink pajamas with small white hearts, bunny slippers')
  'aodai'    = @('a traditional Vietnamese men''s ao dai in royal blue with a subtle gold pattern, white trousers, black shoes', 'a traditional Vietnamese ao dai in soft red with small gold flowers, long side slits, white silk trousers, red flat shoes')
  'overalls' = @('yellow denim overalls over a red and white striped T-shirt, red sneakers', 'yellow denim overall dress over a white T-shirt with a red collar, red shoes')
  'party'    = @('a navy blue suit with a white shirt and a red bow tie, black shoes', 'a lilac princess ball gown with puff sleeves and a layered tulle skirt, silver shoes')
  # Everyday casual (December 2026 second wave): what most couples wear most days.
  'tee'      = @('a red T-shirt with a small white heart on the chest, blue jeans, white sneakers', 'a white T-shirt with a small pink heart on the chest tucked into a high-waisted blue denim skirt, white sneakers')
  'stripes'  = @('a navy and white striped long-sleeve top, olive green chinos, white canvas shoes', 'a navy and white striped Breton top, a red A-line midi skirt, white canvas shoes')
  'flannel'  = @('an open green and navy plaid flannel shirt over a white T-shirt, black jeans, brown boots', 'a black T-shirt, light blue jeans, a red and black plaid flannel shirt tied around the waist, white sneakers')
  'polo'     = @('a sky blue polo shirt, navy shorts, white sneakers', 'a mint green polo dress with a white collar, white sneakers')
  'bomber'   = @('an olive green bomber jacket over a black T-shirt, black jeans, white sneakers', 'a glossy pink satin bomber jacket over a white T-shirt, black leggings, white sneakers')
  'sweats'   = @('a grey crewneck sweatshirt with a small red heart, black jogger pants, white sneakers', 'an oversized lavender crewneck sweatshirt with a small white heart, black leggings, white sneakers')
  'summer'   = @('a short-sleeve mint linen shirt, navy shorts, brown sandals', 'a butter yellow sundress with small white daisies and thin straps, white sandals')
  'street'   = @('an oversized orange T-shirt, wide olive green cargo pants with pockets, chunky white sneakers', 'an oversized lilac T-shirt, wide grey cargo pants with pockets, chunky white sneakers')
  'leather'  = @('a black leather biker jacket over a white T-shirt, blue jeans, black boots', 'a black leather biker jacket over a red knee-length dress, black boots')
  'autumn'   = @('a burgundy knit sweater under an open olive green coat, dark jeans, brown boots', 'a mustard yellow coat over a burgundy turtleneck, a black skirt, black tights, brown ankle boots')
  'couple'   = @('a matching couple outfit: a white T-shirt printed with the LEFT half of a big red heart on the chest, blue jeans, white sneakers', 'a matching couple outfit: a white T-shirt printed with the RIGHT half of a big red heart on the chest, blue jeans, white sneakers')
  'date'     = @('a light blue button-up shirt with rolled sleeves, navy chinos, brown loafers', 'a pink floral wrap dress to the knees, white flat shoes')
  'lounge'   = @('a soft sky blue knitted loungewear set (long-sleeve top and trousers), grey slippers', 'a soft pink knitted loungewear set with a long open cardigan, white fluffy slippers')
  'kitchen'  = @('a navy cooking apron over a white T-shirt, blue jeans, white sneakers', 'a red gingham cooking apron over a yellow knee-length dress, white shoes')
  # Outings: beach, mountains, travel.
  'surf'     = @('a navy long-sleeve rash guard with orange stripes, orange board shorts, blue flip-flops', 'a teal long-sleeve rash guard with pink stripes, pink board shorts, pink flip-flops')
  'resort'   = @('a white linen shirt with an open collar, light blue linen shorts, brown sandals', 'a turquoise one-piece swimsuit with a sheer white sarong tied at the waist, white flip-flops')
  'trek'     = @('a red waterproof mountain shell jacket, grey trekking trousers, thick socks, brown hiking boots, backpack straps over the shoulders', 'a teal fleece mountain jacket, black hiking leggings, thick socks, brown hiking boots, backpack straps over the shoulders')
  'camping'  = @('an orange fleece pullover, olive cargo trousers, brown boots', 'a red puffer vest over a grey long-sleeve top, olive cargo trousers, brown boots')
  'travel'   = @('a comfy navy zip track jacket, grey jogger pants, white sneakers, a small black crossbody bag', 'an oversized pale blue denim shirt over a white T-shirt, black leggings, white sneakers, a small pink crossbody bag')
  'festival' = @('a pink and blue tie-dye T-shirt, denim shorts, white sneakers', 'a white boho dress with colourful embroidered flowers, brown ankle boots')
  'cycling'  = @('a yellow cycling jersey without logos, black cycling shorts, white sneakers', 'a pink cycling jersey without logos, black cycling shorts, white sneakers')
  'garden'   = @('a green gardening apron over a blue checked shirt, grey trousers, yellow rubber boots', 'a lavender gardening apron over a white blouse, a denim skirt, green rubber boots')
  'safari'   = @('an olive green safari shirt with chest pockets, dark brown shorts, brown boots', 'an olive green safari shirt dress with a brown belt, brown boots')
  'yoga'     = @('a grey T-shirt, navy jogger pants, grey sneakers', 'a lilac sports top with a matching long-sleeve wrap, black yoga leggings, grey sneakers')
  # Swimwear (cute and modest, sticker style).
  'bikini'   = @('red and white striped swim trunks, no shirt, blue flip-flops', 'a pink polka-dot two-piece swimsuit: a ruffled swim top with short flutter sleeves and a matching flared swim skirt, white flip-flops')
  'swimsuit' = @('navy swim trunks with a white side stripe, a white towel around the neck, navy flip-flops', 'a sky blue one-piece swimsuit with a small white bow and a short flared skirt, white flip-flops')
  'retroswim'= @('a vintage red and white horizontally striped one-piece tank swimsuit to mid-thigh, red flip-flops', 'a vintage red one-piece swimsuit with white polka dots, a halter neck and a short flared skirt, red sandals')
  'poolfloat'= @('bright yellow swim trunks and a yellow rubber duck swim ring around the waist, no shirt, yellow flip-flops', 'a lavender tankini with a pink flamingo swim ring around the waist, pink flip-flops')
  # Traditional dress from around the world, drawn respectfully (no caricature).
  'yukata'   = @('a traditional Japanese navy yukata with a white wave pattern, a grey obi belt, wooden geta sandals with white socks', 'a traditional Japanese pink yukata with a cherry blossom pattern, a red obi tied in a bow at the back, wooden geta sandals with white socks')
  'hanbok'   = @('a traditional Korean hanbok: a light blue jeogori jacket with a white collar band, a navy vest, loose white baji trousers tied at the ankles, white shoes', 'a traditional Korean hanbok: a short yellow jeogori jacket with a white collar band and a red otgoreum ribbon, a full high-waisted pink chima skirt to the ankles, white shoes')
  'qipao'    = @('a traditional Chinese red tang suit jacket with gold frog-knot buttons and a mandarin collar, black trousers, black cloth shoes', 'a traditional Chinese red qipao dress with a gold peony pattern, a mandarin collar and frog-knot buttons, knee length, red flat shoes')
  'kurta'    = @('a traditional Indian cream-white (ivory, not green) kurta with gold embroidery at the collar, white churidar trousers, gold embroidered mojari shoes', 'a traditional Indian magenta and gold sari draped over one shoulder with a gold border, a short gold blouse, gold sandals')
  'dirndl'   = @('traditional Bavarian brown leather lederhosen shorts with suspenders over a white shirt, green knee socks, brown shoes', 'a traditional Bavarian dirndl: a green bodice laced in front, a white puff-sleeve blouse, a red skirt with a pink apron, white socks, black shoes')
  'kilt'     = @('a traditional Scottish red tartan kilt with a small sporran pouch, a white shirt, a dark green vest, white knee socks, black shoes', 'a traditional Scottish outfit: a red tartan pleated kilt skirt, a white blouse, a dark green knitted vest, white knee socks, black shoes')
  'mexico'   = @('a traditional Mexican white guayabera shirt with pleats and embroidery, a red sash belt, black trousers, brown shoes', 'a traditional Mexican folklorico outfit: a white blouse with colourful embroidered flowers and a full ankle-length ribbon-trimmed skirt in red, yellow and green, red shoes')
  'aloha'    = @('a blue Hawaiian aloha shirt with white hibiscus flowers, beige shorts, brown sandals', 'a pink Hawaiian muumuu dress with white hibiscus flowers to the knees, brown sandals')
  'ankara'   = @('a West African dashiki shirt in bright orange with a black and gold embroidered neckline, matching orange trousers, brown sandals', 'a West African ankara print wrap dress in orange, teal and yellow geometric patterns, knee length, gold sandals')
  # Going out.
  'beach'    = @('turquoise swim shorts with a palm leaf print, a white tank top, blue flip-flops', 'a coral sundress with white polka dots and thin straps, straw sandals')
  'rain'     = @('a bright yellow hooded raincoat (hood down) with toggles, green rain boots', 'a pink raincoat with white polka dots (hood down), yellow rain boots')
  'sporty'   = @('a red and white zip-up tracksuit with stripes on the sleeves, white sneakers', 'a mint green zip-up tracksuit with white stripes, white sneakers')
  'hiking'   = @('an olive green hiking jacket, beige cargo shorts, grey socks, brown hiking boots', 'a red and black plaid flannel shirt, denim shorts, grey socks, brown hiking boots')
  'picnic'   = @('a white short-sleeve shirt, beige chinos with a brown belt, brown loafers', 'a red gingham picnic dress with a white round collar, white socks, red Mary Jane shoes')
  'ski'      = @('an orange and navy ski jacket and navy ski trousers, chunky white snow boots', 'a white and sky-blue ski suit with a fluffy white collar, chunky white snow boots')
  'campus'   = @('a navy varsity jacket with white sleeves and a big letter-free heart patch, a white T-shirt, blue jeans, white sneakers', 'a cream knitted cardigan over a white shirt, a navy plaid pleated skirt, white socks, brown loafers')
  'denim'    = @('a light denim jacket over a white T-shirt, black jeans, white sneakers', 'an oversized pastel yellow sweater, a denim skirt, white sneakers')
  'cozy'     = @('a chunky mustard yellow cable-knit sweater (not cream, not beige), brown corduroy trousers, brown boots', 'a lilac cable-knit sweater dress, white tights, brown ankle boots')
  'western'  = @('a red plaid shirt, a brown suede vest, blue jeans, brown cowboy boots', 'a light denim dress with a fringed brown suede vest, brown cowboy boots')
  'sailor'   = @('a white and navy sailor suit with a navy collar and a red neckerchief, navy shorts, white socks, black shoes', 'a white and navy sailor dress with a navy collar and a red bow, white socks, black shoes')
  # More traditional dress.
  'thai'     = @('a traditional Thai outfit: a white high-collar raj pattern jacket with gold buttons and a purple silk chong kraben, white socks, black shoes', 'a traditional Thai chut thai: a gold silk sabai draped over one shoulder and a long purple silk pha sin skirt with a gold border, gold sandals')
  'batik'    = @('an Indonesian long-sleeve batik shirt in brown and gold patterns, black trousers, black shoes', 'an Indonesian kebaya: a white embroidered lace blouse over a brown and gold batik wrap skirt to the ankles, gold sandals')
  'barong'   = @('a Filipino barong tagalog: a long-sleeve cream-white (ivory, not blue) shirt with fine embroidery, worn untucked over black trousers, black shoes', 'a Filipiniana dress in pale yellow with tall butterfly sleeves and an ankle-length skirt, white shoes')
  'vyshyvanka' = @('a Ukrainian vyshyvanka: a white linen shirt with red and black cross-stitch embroidery at the collar and cuffs, a red sash, navy trousers, black boots', 'a Ukrainian vyshyvanka: a white linen blouse with red and black cross-stitch embroidery, a red wrap skirt, red boots')
  # Sleep and home.
  'onesie'   = @('a cosy brown bear onesie pajama with the hood down and small round ears on the hood behind the head, footed', 'a cosy white bunny onesie pajama with the hood down and long ears on the hood behind the head, footed')
  'robe'     = @('a fluffy light blue bathrobe tied with a belt over striped pajama trousers, blue slippers', 'a long pale pink nightgown under a fluffy white bathrobe tied with a belt, pink slippers')
  # Occasions.
  'office'   = @('a white shirt with a blue tie, a grey vest, grey trousers, brown shoes', 'a beige blazer over a white blouse, a black knee-length skirt, black flat shoes')
  'wedding'  = @('a white tuxedo with a pink rose boutonniere, a white bow tie, white shoes', 'a white wedding gown with a lace bodice, short sleeves and a full flowing skirt to the floor, white shoes')
  'xmas'     = @('a red Christmas sweater with a white reindeer and snowflake pattern, green trousers, brown boots', 'a green Christmas sweater dress with white snowflakes and a red collar, red tights, brown boots')
  'halloween'= @('a vampire costume: a black cape with a red lining and a high collar over a white shirt and black vest, black trousers', 'a cute witch costume: a purple dress with orange stripes on the hem, purple and black striped stockings, black boots (no hat)')
  'stage'    = @('a sparkly silver sequin stage jacket over a black shirt, black trousers, white sneakers', 'a sparkly pink idol stage dress with ruffles and a big bow at the waist, white boots')
  'royal'    = @('a fairy-tale prince outfit: a royal blue jacket with gold epaulettes and buttons, a short white cape, white trousers, brown boots', 'a fairy-tale princess gown in rose pink with gold trim, puff sleeves and a short gold cape, pink shoes')
  # Sports and jobs.
  'soccer'   = @('a blue and white football jersey without numbers or logos, white shorts, blue knee socks, football boots', 'a red and white football jersey without numbers or logos, white shorts, red knee socks, football boots')
  'tennis'   = @('a white polo shirt with a green trim, white shorts, white sneakers', 'a white pleated tennis dress with pink trim, white sneakers')
  'gym'      = @('a black tank top, grey sweat shorts, white sneakers', 'a lavender T-shirt, black leggings, white sneakers')
  'chef'     = @('a white double-breasted chef jacket, a red neckerchief, a black apron, black trousers', 'a white double-breasted chef jacket, a pink neckerchief, a pink apron, black trousers')
  'doctor'   = @('a white lab coat over light blue scrubs, a stethoscope around the neck, white shoes', 'a white lab coat over pink scrubs, a stethoscope around the neck, white shoes')
  'astronaut'= @('a white astronaut space suit with orange patches and a chest control panel, no helmet, white boots', 'a white astronaut space suit with pink patches and a chest control panel, no helmet, white boots')
}
foreach ($c in $costumes.Keys) {
  foreach ($w in 'an', 'minh') {
    $what = $costumes[$c][$(if ($w -eq 'an') { 0 } else { 1 })]
    $jobs["$w-$c-stand"] = @('stand', $what, $w)
    $jobs["$w-$c-bust"] = @('bust', $what, $w)
  }
}
$running = @()
foreach ($n in $jobs.Keys) {
  if ($only.Count -and $only -notcontains $n) { continue }
  if (Test-Path "$d\sheet-$n.png") { continue }
  $j = $jobs[$n]
  $running += Start-Job -ArgumentList $d, $n, $j -ScriptBlock {
    param($d, $n, $j)
    & "$using:PSScriptRoot\gen_wardrobe.ps1" -kind $j[0] -name $n -what $j[1] -who $(if ($j.Count -gt 2) { $j[2] } else { '' })
  }
  while (($running | Where-Object State -eq 'Running').Count -ge 4) { Start-Sleep 5 }
}
$running | Wait-Job | Receive-Job
