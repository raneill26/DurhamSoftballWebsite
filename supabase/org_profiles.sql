-- ============================================================================
-- Partner profiles (the long write-up shown on each team page)
--
-- Run once in the Supabase SQL editor. Safe to run again.
-- Requires golive_09_org_profile.sql to have been run first, which is what
-- adds organizations.profile.
--
-- blurb  = the short teaser on the homepage spotlight
-- profile = this file, the full write-up on /charity.html
--
-- WHERE THE WORDS COME FROM
-- Every profile below is the copy the league already published on that
-- partner's own team page at durhamsoftball.com/teams/<slug>/, which in most
-- cases was supplied by the charity itself. Nothing is invented. These are
-- real nonprofits, and a plausible but wrong mission statement on a charity's
-- own page would be worse than a short one.
--
-- Blank lines separate paragraphs. charity.html splits on /\n{2,}/, so the
-- blank lines below are load-bearing.
--
-- $$ quoting throughout, so apostrophes need no escaping.
-- ============================================================================

update organizations set profile = $$The Animal Protection Society of Durham is a 501(c)(3) nonprofit that has been helping animals in the Durham community since 1970, and has managed the Durham County Animal Shelter since 1990. The shelter relies on donations to feed, shelter and treat the nearly 5,000 animals that come through its doors each year.

Their mission is to build lifelong bonds between people and animals through education, community outreach and the care they provide to every animal that arrives, whatever its condition.

Funds raised by Durham Softball help cover food, enrichment and medical treatment for the animals waiting for a home.$$ where id = 'aps';

update organizations set profile = $$Urban Ministries of Durham is the primary point of connection in Durham for people who are homeless, hungry, or otherwise in need. Some 4,000 volunteers a year make that possible, serving roughly 6,000 people.

As Durham's primary public homeless shelter, Urban Ministries welcomes neighbors regardless of race, ethnicity, religious belief or non-faith, sexual orientation, gender identity, or disability. Last year 118 people ended their homelessness there.

The Community Shelter follows a housing-first, low-barrier approach, serving nearly 850 men, women and children a year.

The Community Café serves three meals a day, seven days a week, 365 days a year, free to anyone who comes through the door.

The Food Pantry and Clothing Closet provide groceries and gently used clothing to over 500 households a year.$$ where id = 'umd';

update organizations set profile = $$Senior PharmAssist promotes healthier living for older adults in Durham by helping them obtain and better manage needed medications, and by providing tailored health education, Medicare insurance counseling, community referrals, and advocacy.

Senior PharmAssist is a 501(c)(3) nonprofit organization that has been providing services to older adults in Durham since 1994. It serves Durham adults aged 60 and over with financial assistance to access cost-prohibitive prescription medications, medication therapy management, and tailored community referrals. As the Seniors' Health Insurance Information Program (SHIIP) coordinating site in Durham, Senior PharmAssist also provides unbiased Medicare insurance counseling to any Durham resident, regardless of age or income. The goal is to work with older adults, their care partners, healthcare providers, and community resources to help participants remain as healthy, independent, and engaged as possible for as long as possible.

Funds raised by the Durham Softball League allow Senior PharmAssist to provide financial assistance, medication therapy management, tailored community referrals, and Medicare insurance counseling to every Durham resident who needs their help. Community support also helps with outreach, so word reaches as many people as possible about the program and how to access its services.

Senior PharmAssist is located inside the Durham Center for Senior Life at 406 Rigsbee Avenue, Suite 201, Durham, NC 27701.$$ where id = 'spa';

update organizations set profile = $$Josh's Hope was co-founded by Steve and Julie Jarrell Bailey in 2010 following the 2008 murder of their son, Josh, who lived with lifelong mental health issues and learning disabilities. Josh was adopted by the Baileys in 1996 at the age of 8 and lost his Medicaid benefits on his 18th birthday, leaving him unable to consistently access his mental health treatment. Without the structure in services and supports he formerly had in place, Josh struggled with stability and began to self-medicate.

Always wanting to fit in with others, he was easily exploited. In the end, these things led to him being in the wrong place at the wrong time with the wrong people, and it cost him his life. The Baileys felt that if there had been a program in place able to offer him structured days with job skills training in a supportive environment, Josh would still be alive. Since no such program existed, they decided to create one.

Josh's Hope serves young adults who live with a mental health condition or substance disorder, providing vocational training in woodworking, metalwork and farming for clients while also providing emotional support and educational workshops for parents.$$ where id = 'josh';

update organizations set profile = $$Meals on Wheels of Durham, Inc. is a nonprofit agency committed to enhancing the quality of life for eligible homebound adults in the community. Its mission is to serve the elderly, frail, disabled, convalescing, and others who cannot provide proper nutrition for themselves. Dedicated volunteers deliver lunches to clients each weekday, with the objective of improving their nutritional status and health. The goal is that this combination of nutritious meals and social contact will help clients remain independent as long as possible.

Meals on Wheels of Durham delivers a nutritious meal, a safety check and a smile that serves as a lifeline to seniors of limited mobility. This combination goes well beyond fighting the battle against the hunger that threatens one in six of America's seniors. It provides the support and peace of mind that enable them to remain safely and securely in their own homes as they continue to age. Staying at home means seniors remain happier, extend their independence, and stay connected to the communities and surroundings that provide them comfort. The powerful side effect is that seniors can stay out of expensive nursing facilities and hospitals.

Their mission is to enhance the quality of life for seniors, people with disabilities, and other eligible citizens in the community who are unable to provide proper nutrition for themselves. Their vision is to have the capacity to ensure that any member of the community who needs their services will receive them.$$ where id = 'mow';

update organizations set profile = $$In 2004, after watching a television program about the national Miracle League, local businessmen Robin Rose and Tony Withers were inspired to establish the Miracle League of the Triangle. The goal was simple: provide children with special needs the opportunity to play America's favorite pastime. Their hope was to have 40 children and at least 100 volunteers for Opening Day.

On September 16, 2006, the Miracle League of the Triangle opened its first season at Andy's Foundation Ball Field with more than 100 players and 200 volunteers from throughout the Triangle.

Less than eight years later, a second field was built in north Raleigh. Between the two locations they serve nearly 400 players with special needs each season on 30 teams. In the spring of 2015 the program expanded to offer an Adult League age group and a competitive camp. Approximately 4,000 volunteer opportunities exist each year. There are roughly 250 Miracle League organizations across the United States, Puerto Rico, Canada and Australia, serving more than 200,000 children and adults with disabilities worldwide.

Their vision: everyone deserves to experience joy and community through baseball. Their mission: to create positive life experiences for children and adults with special needs and for their families through baseball.

Everything the Miracle League does is meant to be player-centered and to create an accepting, safe and fun environment. All players with special needs, regardless of race, religion or economic ability, should have the opportunity to participate. Integrity is practiced in all that they do. Development of people, from board to staff to coaches to volunteers, and collaboration with families and community, are both critical to their success.$$ where id = 'mlt';

update organizations set profile = $$At Housing for New Hope we are opening doors to security, sustainability and empowerment by helping those who are experiencing homelessness, and those at risk of it, to end their housing crisis, overcome the obstacles that stand in the way of stable housing, and experience the freedom and dignity of a place to call home.

For too many people stuck in the cycle of poverty and experiencing homelessness, an open door may be simply a figure of speech.

At Housing for New Hope, we open doors in both a figurative and literal way in people's lives. Through comprehensive and compassionate services, we support our clients, individuals and families alike, toward finding their own brighter tomorrow. Housing for New Hope aims to end homelessness in the city of Durham one valuable person at a time, by empowering and assisting clients in finding and maintaining housing, a front door to call their own.$$ where id = 'hfnh';

update organizations set profile = $$At Girls on the Run, we inspire girls to recognize their inner strength and celebrate what makes them one of a kind. Trained coaches lead small teams through research-based curricula that include dynamic discussions, activities and running games. Over the course of the ten-week program, girls in 3rd through 8th grade develop essential skills to help them navigate their worlds and establish a lifetime appreciation for health and fitness. The program culminates with girls positively impacting their communities through a service project, and being physically and emotionally prepared to complete a celebratory 5K event.

Girls face social pressures and conflicting messages about how they should act and who they should be. Studies show that by adolescence, girls' confidence drops about twice as much as boys'. Friendships become more complicated and challenging, girls' perception of their academic ability declines, the likelihood of anxiety and depression increases, and participation in physical activity plummets. It doesn't have to be this way. We believe that every girl is inherently full of power and potential. By knowing they are the leaders of their own lives, these are the girls who will change the world.

Girls on the Run of the Triangle is an independent council of Girls on the Run International, established in 2000 to serve Wake, Durham and Orange Counties. Since inception it has served more than 12,000 girls across the Triangle. The true success of the program, however, is not told in the numbers but in the words of the girls who participate: "I know that whatever I set my mind to do, I can do." "As a Girl on the Run I learned how to be comfortable in my own skin!"

Girls on the Run believes that all girls and communities should have access to its programs. The council works to eliminate barriers to participation, to keep creating programming that engages all communities, to be intentional about staff and volunteer diversity, and to promote a culture of inclusion across the organization.$$ where id = 'gotr';

-- NCFFF published only this one paragraph on their team page. Left at its real
-- length rather than padded; the charity can send more and it can be pasted
-- into the Partners tab.
update organizations set profile = $$North Carolina Fallen Firefighters Foundation leads the effort to remember North Carolina's fallen firefighters, and takes care of the families and fire departments who have experienced a firefighter death in the line of duty. The NCFFF endeavors to cultivate a fraternal spirit among firefighters as they endure the loss of a fellow firefighter.$$ where id = 'ncfff';

-- Same situation as NCFFF: one published paragraph, left as it stands.
update organizations set profile = $$South Durham Little League is part of Little League Baseball, Incorporated, a nonprofit organization with the mission to promote, develop, supervise, and voluntarily assist in all lawful ways the interest of those who will participate in Little League Baseball and Softball.

Through proper guidance and exemplary leadership, the Little League program assists youth in developing the qualities of citizenship, discipline, teamwork and physical well-being.$$ where id = 'sdll';

update organizations set profile = $$NCCADV leads the movement to end domestic violence in North Carolina. It is a Durham-based, statewide organization dedicated to strengthening the network of people serving survivors of intimate partner violence. NCCADV works with and for survivors, domestic violence agencies, allied professionals, and community partners to create a state safe for all and free from intimate partner violence.

Since 1981, NCCADV has supported quality services across the state that meet survivors' needs. The coalition makes an impact at the local and state level by addressing the root causes of intimate partner violence, improving the services and systems that survivors access, providing resources, technical assistance and training, and advocating for strong protections and support for all survivors.

With the Durham Softball League's help, NCCADV can better support the individuals and agencies working to improve the services and systems affecting survivors in their communities, and advocate for system and policy changes. Its programs include direct legal services for survivors who cannot otherwise afford legal advice or representation, and child advocacy and services enhancement focusing on youth affected by domestic violence and teen dating violence.$$ where id = 'nccadv';

update organizations set profile = $$PORCH-Durham provides supplemental food to children and families of Durham through several programs. Using a volunteer neighborhood-based food drive model, PORCH collects between 4,000 and 5,000 pounds of food every month. Along with that food and with monetary donations and grants, they reach around 2,500 Durham residents monthly.

PORCH-Durham's mission is to support food-insecure children and families of Durham through BackPack Buddies, school pantries and community pantries.$$ where id = 'porch';

update organizations set profile = $$Vets To Vets United, Inc. (Veterinarians to Veterans United) is a 501(c)(3) nonprofit organization created to unite veterans and dogs for a common goal: improving and saving lives.

By pairing veterans with dogs, Vets To Vets United significantly improves a veteran's life by providing companionship and help with a mental or physical disability, and saves the life of a dog facing euthanization by adopting the animal from a local animal shelter.

The benefits of companion, therapeutic and service dogs for veterans living with depression, post-traumatic stress disorder and other disabling conditions are well known. This kind of human and animal bond creates a lifelong, loving relationship between two souls, provides therapeutic interventions that can improve a veteran's mental and physical health, and promotes a healthier, more productive community by increasing independence for men and women veterans with disabling medical and physical conditions.$$ where id = 'v2v';

-- C2C published one short paragraph. Left as it stands rather than padded.
update organizations set profile = $$Crayons2Calculators supports Durham teachers by providing the supplies they need for classroom success.

Teachers must often buy school supplies for their students and classrooms out of pocket. At C2C, teachers shop for the supplies they need free of charge.

Their belief is simple: when you support our teachers, you support our kids.$$ where id = 'c2c';

update organizations set profile = $$Right here in Durham, there are families who need help. Families without a place to live. Families with young children. Families in need.

Families Moving Forward offers a temporary home to families with children in the crisis of homelessness. Working together, they create a path to stability and self-sufficiency through personalized services and ongoing community support.$$ where id = 'fmf';

update organizations set profile = $$Preservation Durham's mission is protecting Durham's culturally diverse history, heritage, and historic assets through education, advocacy, and action.

Preservation Durham works to protect Durham's unique sense of place by sharing its passion and knowledge. The organization offers education and advocacy to the public, to stakeholders and to public officials. It encourages everyone to preserve the places they love, and shows them how. It collaborates to protect Durham for future generations.

The league's donation goes toward supporting Preservation Durham's advocacy initiatives for the historical preservation of Durham spaces. Recent work has included advocacy for places like the Home Security Life Building, the Durham Athletic Park, and The Chicken Hut. That advocacy ranges from recognizing these spaces by applying for local and national landmark status, to highlighting their importance through the plaque program, to raising awareness of the need to protect these sites within the community.$$ where id = 'presdur';

update organizations set profile = $$SwingPals' mission is to build a foundation of health and strong character in children facing adversity. SwingPals uses golf as a medium through which students develop mindfulness and self-regulation skills, empowering them to pursue their passion and fulfill their potential to create positive change in their community.

The program's goals are to impact the lifelong health and wellness of its students, to develop in each student a deep sense of integrity and personal character, to make sure all students are successful through high school and have an opportunity to enroll in college, and to create change within and improve the school community so that all students may benefit from SwingPals.

SwingPals is guided by a set of principles: serve children who face economic and social adversity; promote and support mental, physical and emotional health; treat vulnerability as the core of learning and growth; celebrate mistakes rather than fix them; hold that character and integrity endure; believe that success derives from hard work, not talent; guide students on their journey, not ours; and balance acceptance and change.

SwingPals is built on the foundational principle that by developing a sense of safety and confidence in their abilities, students will be able to live healthier and happier lives. To that end, the programming gives students opportunities to improve their ability to emotionally self-regulate and build self-awareness through learning an entirely new sport. Through first-class golf and mindfulness coaching, along with community-focused service projects, students develop mentoring and leadership skills and connection to others, giving them the confidence to step outside their comfort zone and challenge their status quo.$$ where id = 'swing';

update organizations set profile = $$The Bull City Woodshop is a youth-centered organization that guides individual development, fosters community connection, and cultivates creativity through woodworking.

Founded in 2021 by Andrea Bowens, The Bull City Woodshop began as a small operation with a big vision: to create a space where young people could build, learn, and grow through woodworking. Starting with just a few students in her garage, BCW has expanded into a fully equipped workshop educating class loads of students with the support of an amazing volunteer network.

BCW isn't just about making things. It's about mentorship, skill-building, and confidence. Students work on real projects, learn to use professional tools, and even have the opportunity to sell their work. With offerings including after-school classes, home-school programs, and adult workshops, BCW is committed to making hands-on learning accessible to all.$$ where id = 'bcw';

update organizations set profile = $$Keep Durham Beautiful's mission is to build environmentally just, resilient, and beautiful outdoor spaces in cooperation with Durham communities.

Their vision is that everyone in Durham has access to clean, green and beautiful outdoor spaces. That is why they listen and take action every day to learn about the community's environmental needs.

While it is daunting to try to solve the issues challenging our environment alone, Keep Durham Beautiful is here to make it easier. Together we can lay the foundation for a resilient community. An affiliate of Keep America Beautiful, Keep Durham Beautiful is a 501(c)(3) nonprofit. It works in partnership with the City of Durham and Durham County to help residents take action through volunteer opportunities, tool lending, educational programs, and resource coordination. Its environmental stewardship activities focus on litter prevention and community greening where they are most needed.

In spring of 2022, Keep Durham Beautiful launched its Litter Kits in Schools program with the help of a grant. Twenty Durham Public Schools received a fully stocked litter kit including litter grabbers, safety vests, gloves, trash bags, and a Litter and Waste Curriculum Guide aligning with NC Science Standards.

With a reusable litter cleanup kit housed permanently at participating schools, teachers have the tools and flexibility to teach sustainability lessons on their school campus and in the surrounding neighborhoods, without the resource-intensive burden of bringing students to a service project and without the financial cost of purchasing a kit. Keep Durham Beautiful would love the opportunity to expand the program to all 57 public schools in Durham; each kit costs approximately $500.$$ where id = 'kdb';

-- Post 416 published one paragraph. Left as it stands.
update organizations set profile = $$As the only veterans' service organization located in Research Triangle Park, American Legion Post 416 relentlessly champions veterans and military members, supports military families, and works hard to meet the unique needs of the community in the South Durham County and Northwest Wake County area of North Carolina.$$ where id = 'alp416';

update organizations set profile = $$Book Harvest's mission: books for every child, support for every parent, literacy for every community.

Book Harvest is internationally recognized for its work to transform children's literacy. Since 2011 it has provided over 2.4 million books to families in North Carolina, making sure parents have the tools and power to ignite and strengthen their children's literacy. With programs grounded in evidence, Book Harvest believes that literacy starts at birth, in the home, powered by parents, and nourished with books. Their big dream is that one day every child will grow up with a love of books, reading and learning, equipped with the language and literacy tools to thrive in school, work and life.

Donations fuel literacy programs for children from birth; fill over 100 book hubs throughout Durham with an abundant supply of high quality children's books; provide literacy kits for toddlers; stock laundromats with books; equip students for summer reading; host large community events that celebrate learning; and let children discover and keep new favorite books, fostering lifelong reading habits. Every donation supports Book Harvest's vision of literacy and justice for all.$$ where id = 'book';

update organizations set profile = $$Through events, advocacy and education, Bike Durham empowers all people to walk, bike and ride transit more often.

Bike Durham works and hosts events so that everyone can have access to safe, affordable and sustainable transportation regardless of who they are or where they live. They also help Durham Public Schools teach safe riding and cycling skills, so that even children have options for safe, affordable, sustainable transportation.

Alongside the On the Bench initiative, participants in the Adult and Teen Bike Riding series can now earn a free refurbished bicycle. After completing the full course, graduates who need a bike receive a professionally refurbished one along with a helmet, bike lights and a lock. The program removes a common barrier to riding, access to a reliable bike, so participants can keep building confidence and independence on two wheels. By pairing skills training with equipment, Bike Durham helps make sure new riders have what they need to keep biking for transportation, recreation and everyday trips.$$ where id = 'bike';

update organizations set profile = $$The objective of the Bull City Little League is to implant firmly in the children of the community the ideals of good sportsmanship, honesty, loyalty, courage and respect for authority, so that they may be well adjusted, stronger and happier children, and will grow to be good, decent, healthy and trustworthy citizens.

Bull City LL offers a wealth of baseball and softball divisions designed to let area boys and girls develop their skills against other children at a similar stage of development.

Bull City LL owns and maintains its own fields and facilities. There are a number of regular maintenance items every season, and the league also strives to create a safe, modern, family-friendly environment through common sense projects.$$ where id = 'bcll';

update organizations set profile = $$Hope Animal Rescue's mission is to rescue, rehabilitate and re-home the abandoned dogs in North Carolina that need help the most, while assisting members of the community in caring for their dogs and keeping them in their homes. The aim is a community where every dog has a home, and every person who wishes to provide a loving home may do so regardless of age, race, gender or socio-economic status.

Hope Animal Rescue is an all-volunteer-run 501(c)(3) nonprofit organization. It was founded in 2013 by a mother-daughter duo and has grown tremendously since. Without a physical shelter, its dogs live in volunteer foster homes across the Triangle region. Each year the rescue helps find new homes for roughly 500 abandoned dogs.

Funds raised help the dogs in their care that have been pulled from shelters across North Carolina, covering some of the cost of food, behavioral training, enrichment and medical care.$$ where id = 'hope';

update organizations set profile = $$TreesDurham's mission is to maintain a 50% tree canopy cover across Durham City and County while creating a socially just, healthy and sustainable tree canopy.

Trees provide essential benefits, from cleaning our air and water to combatting climate change and boosting biodiversity. Saving, planting and advocating for trees in Durham connects people to nature and helps integrate the natural world into everyday life. One native oak can host over 200 different types of caterpillars, bringing moths and butterflies into our neighborhoods.

TreesDurham achieves its mission through three main activities. It organizes and supports tree planting events, focusing on areas which lack trees, have experienced environmental degradation, or are where vulnerable people live, learn, play and work. It provides education and outreach around trees, particularly building non-traditional allies such as people of color, people of faith, schools, community centers and businesses, anyone who will join in using trees to increase the health, wealth and happiness of the planet. And it advocates for tree-friendly actions and policies by meeting with elected officials, providing policy recommendations, and helping residents engage in the democratic process, in the belief that protecting and planting trees requires sustained, systematic processes from both government and residents.$$ where id = 'treesd';

update organizations set profile = $$Durham Bulls Youth Athletic League is committed to providing free youth sports programs in a safe, inclusive and competitive environment in which young people in Durham can develop athletic and social skills, enjoy being active, and build healthy relationships with teammates and supportive adults.

DBYAL provides a youth baseball league each year for kids 6 to 12 years old. It also works with local organizations and schools to provide soccer and basketball, and hopes to expand to other sports as the organization grows. Keeping these programs free for families in Durham is a commitment, not an aspiration.

DBYAL was established over 30 years ago and has always offered baseball for the community. Basketball has been offered in many years, and the league hopes to make it a more consistent program much like its baseball league. DBYAL is working to raise the money to rent gyms, pay officials, print jerseys and buy basketball equipment so a league can be offered, and plans to partner with local schools to make that happen.$$ where id = 'dbyal';

update organizations set profile = $$Central Piedmont Community Action of North Carolina assists low-income families and individuals, including the working poor, in moving from poverty to self-sufficiency and better lives for their families.

Services are intended to help participants achieve employment, adequate income levels, and stable and secure households. All services are free, and may include case management, employment support, education and training support, help with basic needs such as housing, transportation and child care, and information and referral.$$ where id = 'cpcanc';

update organizations set profile = $$Don't Waste Durham works toward its mission by implementing prevention programs that eliminate single-use disposables like polystyrene foam takeout containers and plastic bags, advocating for evidence-based policy change around waste reduction, and raising awareness about waste reduction while encouraging reusable, compostable and recyclable alternatives.$$ where id = 'dwd';

update organizations set profile = $$Play NC hosts recreational sports and games to raise awareness and donations for local charity sponsors.

The goal is to give every recreational sports game a purpose beyond the playing field. Play NC is trying to make donating more fun, and gives local nonprofits an outlet to interact with the community in ways that don't involve just asking for money. The focus is on providing a high-quality game first, then making enough profit to provide significant financial support to local causes. Playing in a Play NC competition means helping something greater than the game itself, which we think makes the game more fun.

Our greatest successes are when players become volunteers. Through a Play NC league, players learn about our charities, the work they do for the community, and why we chose to support them. We have connected dozens of people with causes they relate to who might never have heard of the charity without our network of organizations. We will not be these organizations' largest donors, but we can still do the most good by engaging potential volunteers and promoting our partners through our network of local players.

We hope you'll play.$$ where id = 'plaync';
