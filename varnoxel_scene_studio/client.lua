local opened=false
local page='Home'
local cursor=1
local history={}
local entities={}
local selected=nil
local cam=nil
local grabbed=false
local spoonTarget=nil
local spoonOffset=nil
local distance=4.0
local speed=4.0
local fov=60.0
local busy=false
local frozenPlayer=nil
local function notice(s) BeginTextCommandThefeedPost('STRING'); AddTextComponentSubstringPlayerName(s); EndTextCommandThefeedPostTicker(false,false); print('[Varnoxel Studio] '..s) end
local function target() if selected and DoesEntityExist(selected) then return selected end notice('Select an entity first.'); return nil end
local function pedTarget() local e=target(); if e and IsEntityAPed(e) then return e end if e then notice('Select a character first.') end end
local function input(label,default) busy=true; AddTextEntry('CSS_INPUT',label); DisplayOnscreenKeyboard(1,'CSS_INPUT','',default or '','','','',100); while UpdateOnscreenKeyboard()==0 do Wait(0) end; local v=GetOnscreenKeyboardResult(); busy=false; return v end
local function applyFreeze(item)
    local e=item.id
    FreezeEntityPosition(e,item.frozen)
    if not item.frozen then
        SetEntityDynamic(e,true)
        SetEntityHasGravity(e,true)
        ActivatePhysics(e)
        if selected==e then grabbed=false end
    end
end
local function applyImmortal(item)
    local e=item.id
    local on=item.invincible
    SetEntityInvincible(e,on)
    SetEntityCanBeDamaged(e,not on)
    SetEntityProofs(e,on,on,on,on,on,on,on,on)
    if IsEntityAPed(e) then
        SetPedCanRagdoll(e,not on)
        SetPedCanRagdollFromPlayerImpact(e,not on)
        SetPedSuffersCriticalHits(e,not on)
        SetPedDiesWhenInjured(e,not on)
        SetPedDiesWhenInWater(e,not on)
    end
end
local function toggleImmortal(item)
    if not item or not DoesEntityExist(item.id) then notice('Select an entity first'); return end
    item.invincible=not item.invincible
    applyImmortal(item)
    notice('Immortality: '..(item.invincible and 'On' or 'Off'))
end
local groups={}
for _,name in ipairs({'Enemy','Neutral','Friendly'}) do
    local _,hash=AddRelationshipGroup('CSS_'..name)
    groups[name]=hash
end
local function selectedItem()
    for _,item in ipairs(entities) do if item.id==selected and DoesEntityExist(item.id) then return item end end
end
local props={}
local propDefaults={}
local propOverrides={}
local propIndex=1
local propStep=0.01
local function copyProp(p)
    local t={}; for i=1,6 do t[i]=(p.offset or {})[i] or 0 end
    return {model=p.model,bone=p.bone or 57005,offset=t}
end
local function propKey(a,i,e) return 'css_prop_v2:'..(e==PlayerPedId() and 'player:' or 'clone:')..a[2]..':'..a[3]..':'..i end
local function attachLive(o,e,p)
    local t=p.offset
    AttachEntityToEntity(o,e,GetPedBoneIndex(e,p.bone),t[1],t[2],t[3],t[4],t[5],t[6],false,false,false,true,2,true)
end
local function resolvedProp(a,i,p,e)
    local key=propKey(a,i,e)
    propDefaults[key]=copyProp(p)
    if not propOverrides[key] then
        local raw=GetResourceKvpString(key)
        if raw then local ok,v=pcall(json.decode,raw); if ok and type(v)=='table' and type(v.model)=='string' and type(v.bone)=='number' and type(v.offset)=='table' then propOverrides[key]=copyProp(v) end end
    end
    return copyProp(propOverrides[key] or p),key
end
local function clearProps(e)
    local entry=props[e]; if not entry then return end
    for _,o in ipairs(entry.objects) do if DoesEntityExist(o) then DeleteEntity(o) end end
    props[e]=nil
end
local function applyBehavior(item)
    local e=item.id
    if not DoesEntityExist(e) or not IsEntityAPed(e) or IsEntityDead(e) then return end
    local p=PlayerPedId()
    local group=groups[item.behavior]
    SetPedRelationshipGroupHash(e,group)
    local pg=GetPedRelationshipGroupHash(p)
    SetRelationshipBetweenGroups(item.behavior=='Enemy' and 5 or item.behavior=='Friendly' and 0 or 3,group,pg)
    SetRelationshipBetweenGroups(5,groups.Enemy,groups.Friendly)
    SetRelationshipBetweenGroups(5,groups.Friendly,groups.Enemy)
    clearProps(e); ClearPedTasksImmediately(e)
    SetBlockingOfNonTemporaryEvents(e,item.frozen or item.activity=='Idle' and item.behavior=='Neutral')
    SetPedFleeAttributes(e,0,false)
    SetPedCombatAttributes(e,5,true)
    if item.frozen then return end
    if item.behavior=='Enemy' then TaskCombatPed(e,p,0,16)
    elseif item.activity=='Follow' then TaskFollowToOffsetOfEntity(e,p,0.0,-2.0,0.0,2.0,-1,1.5,true)
    elseif item.activity=='Flee' then TaskSmartFleePed(e,p,100.0,-1,false,false)
    elseif item.activity=='Defend' then SetBlockingOfNonTemporaryEvents(e,false); TaskGuardCurrentPosition(e,10.0,10.0,true)
    elseif item.activity=='Wander' then TaskWanderStandard(e,10.0,10)
    elseif item.behavior=='Friendly' then
        for _,other in ipairs(entities) do
            if other.behavior=='Enemy' and DoesEntityExist(other.id) and not IsEntityDead(other.id) then TaskCombatPed(e,other.id,0,16); break end
        end
    end
end
local function register(e,name)
    if not e or e==0 or not DoesEntityExist(e) then notice('Creation failed.'); return end
    SetEntityAsMissionEntity(e,true,true)
    if IsEntityAPed(e) then SetBlockingOfNonTemporaryEvents(e,true) end
    local item={id=e,name=name,frozen=true,invincible=true,visible=true,collision=true,behavior="Neutral",activity="Idle"}
    entities[#entities+1]=item
    selected=e; grabbed=false
    applyFreeze(item); applyImmortal(item); if IsEntityAPed(e) then SetPedRelationshipGroupHash(e,groups.Neutral) end
    notice(name..' created')
end
local function forward(rot) local z=math.rad(rot.z); local x=math.rad(rot.x); return vector3(-math.sin(z)*math.cos(x),math.cos(z)*math.cos(x),math.sin(x)) end
local function placement() if cam then return GetCamCoord(cam)+forward(GetCamRot(cam,2))*distance end return GetOffsetFromEntityInWorldCoords(PlayerPedId(),0,2,0) end
local function clone() local p=PlayerPedId(); local e=ClonePed(p,GetEntityHeading(p),false,false); local v=placement(); if e~=0 then SetEntityCoordsNoOffset(e,v.x,v.y,v.z,false,false,false) end; register(e,'Character '..(#entities+1)) end
local function spawn(kind) local name=input('Model name',''); if not name or name=='' then return end; local h=joaat(name); if not IsModelInCdimage(h) or not IsModelValid(h) or (kind=='Ped' and not IsModelAPed(h)) or (kind=='Vehicle' and not IsModelAVehicle(h)) or (kind=='Object' and (IsModelAPed(h) or IsModelAVehicle(h))) then notice('Invalid model'); return end; RequestModel(h); local deadline=GetGameTimer()+5000; while not HasModelLoaded(h) and GetGameTimer()<deadline do Wait(0) end; if not HasModelLoaded(h) then notice('Model load timed out'); return end; local v=placement(); local e; if kind=='Ped' then e=CreatePed(4,h,v.x,v.y,v.z,0,false,false) elseif kind=='Vehicle' then e=CreateVehicle(h,v.x,v.y,v.z,0,false,false) else e=CreateObjectNoOffset(h,v.x,v.y,v.z,false,false,false) end; SetModelAsNoLongerNeeded(h); register(e,name) end
local animationTarget='Selected Clone'
local loopAnim=true
local movingAnim=false
local cancelMovement=false
local playbackSpeed=1.0
local personalAnim=false
local function animationTargets()
    if animationTarget=='Myself' then return {PlayerPedId()} end
    local result={}
    if animationTarget=='All Clones' then
        for _,item in ipairs(entities) do
            if DoesEntityExist(item.id) and IsEntityAPed(item.id) and not IsEntityDead(item.id) then result[#result+1]=item.id end
        end
    else
        local e=pedTarget(); if e and not IsEntityDead(e) then result[1]=e end
    end
    if #result==0 then notice('No living character selected.') end
    return result
end
local function stopAnimation()
    for _,e in ipairs(animationTargets()) do clearProps(e); ClearPedTasksImmediately(e); if e==PlayerPedId() then personalAnim=false end end
end
local function attachProps(e,a)
    if not a.props then return end
    local entry={objects={},slots={},dict=a[2],clip=a[3]}; props[e]=entry
    for i,original in ipairs(a.props) do
        local p,key=resolvedProp(a,i,original,e)
        local h
        local candidates={p.model}
        if original.model=='prop_pen_01' then candidates[#candidates+1]='prop_cs_pen_01'; candidates[#candidates+1]='prop_pencil_01'; candidates[#candidates+1]='prop_pencil_02' end
        for _,model in ipairs(candidates) do
            local hash=joaat(model)
            if IsModelInCdimage(hash) and IsModelValid(hash) then
                RequestModel(hash); local deadline=GetGameTimer()+1500
                while not HasModelLoaded(hash) and GetGameTimer()<deadline do Wait(0) end
                if HasModelLoaded(hash) then h=hash; p.model=model; break end
                SetModelAsNoLongerNeeded(hash)
            end
        end
        if h and HasModelLoaded(h) and DoesEntityExist(e) and not IsEntityDead(e) and props[e]==entry then
            local v=GetEntityCoords(e); local o=CreateObjectNoOffset(h,v.x,v.y,v.z,false,false,false)
            if o~=0 then
                SetEntityAsMissionEntity(o,true,true); SetEntityCollision(o,false,false); SetEntityVisible(o,true,false); ResetEntityAlpha(o)
                if original.model=='prop_pen_01' then print('[Varnoxel Studio] Writing prop loaded: '..p.model) end
                attachLive(o,e,p)
                entry.objects[#entry.objects+1]=o
                entry.slots[#entry.slots+1]={object=o,key=key,data=p}
            else notice('Prop creation failed: '..p.model) end
            SetModelAsNoLongerNeeded(h)
        else notice('Prop unavailable: '..p.model); if h then SetModelAsNoLongerNeeded(h) end end
    end
end
local scenario
local function animate(a)
    if a.scenario then scenario(a.scenario); return end
    local targets=animationTargets(); if #targets==0 then return end
    local d,c=a[2],a[3]; if animationTarget=='Myself' and d:lower():find('clipboard',1,true) then notice('Clipboard is clone-only'); return end; RequestAnimDict(d)
    local deadline=GetGameTimer()+5000
    while not HasAnimDictLoaded(d) and GetGameTimer()<deadline do Wait(0) end
    if not HasAnimDictLoaded(d) then notice('Dictionary unavailable: '..d); return end
    if GetAnimDuration(d,c)<=0 then notice('Clip not found: '..d..' / '..c); return end
    local flags=(loopAnim and 1 or 0)+(movingAnim and 48 or 0)
    for _,e in ipairs(targets) do
        if DoesEntityExist(e) and not IsEntityDead(e) then
            clearProps(e); ClearPedTasksImmediately(e)
            TaskPlayAnim(e,d,c,8.0,-8.0,-1,flags,1.0,false,false,false)
            SetEntityAnimSpeed(e,d,c,playbackSpeed)
            if e==PlayerPedId() then personalAnim=true end
        end
    end
    Wait(350)
    local count=0
    for _,e in ipairs(targets) do if DoesEntityExist(e) and IsEntityPlayingAnim(e,d,c,3) then count=count+1 end end
    if count<#targets then notice('Animation failed: '..a[1]..' ('..count..'/'..#targets..')') end
    for _,e in ipairs(targets) do if DoesEntityExist(e) and IsEntityPlayingAnim(e,d,c,3) then attachProps(e,a) end end
    RemoveAnimDict(d)
end
scenario=function(s)
    if animationTarget=='Myself' and s:lower():find('clipboard',1,true) then notice('Clipboard is clone-only'); return end
    local targets=animationTargets()
    for _,e in ipairs(targets) do
        clearProps(e); ClearPedTasksImmediately(e); TaskStartScenarioInPlace(e,s,0,true)
        if e==PlayerPedId() then personalAnim=true end
    end
    Wait(1000)
    for _,e in ipairs(targets) do if DoesEntityExist(e) and not IsPedUsingScenario(e,s) then notice('Scenario failed: '..s); break end end
end
CreateThread(function()
    while true do
        Wait(100)
        for e,entry in pairs(props) do if not DoesEntityExist(e) or IsEntityDead(e) or not IsEntityPlayingAnim(e,entry.dict,entry.clip,3) then clearProps(e) end end
        if personalAnim and cancelMovement and not cam and (IsControlPressed(0,32) or IsControlPressed(0,33) or IsControlPressed(0,34) or IsControlPressed(0,35)) then
            clearProps(PlayerPedId()); ClearPedTasksImmediately(PlayerPedId()); personalAnim=false
        end
    end
end)
local function cameraOff() spoonTarget=nil; spoonOffset=nil; if cam then RenderScriptCams(false,false,0,true,true); DestroyCam(cam,false); cam=nil end; grabbed=false; ClearFocus(); if frozenPlayer and DoesEntityExist(frozenPlayer) then FreezeEntityPosition(frozenPlayer,false) end; frozenPlayer=nil end
local function cameraToggle() if cam then cameraOff(); return end; local p=GetGameplayCamCoord(); local r=GetGameplayCamRot(2); cam=CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA',p.x,p.y,p.z,r.x,r.y,r.z,fov,true,2); RenderScriptCams(true,false,0,true,true); frozenPlayer=PlayerPedId(); FreezeEntityPosition(frozenPlayer,true); opened=false end
local function go(p) history[#history+1]={page,cursor}; page=p; cursor=1 end
local function back() local h=table.remove(history); if h then page,cursor=h[1],h[2] else opened=false end end
local function remove(e) clearProps(e); if e and DoesEntityExist(e) then DeleteEntity(e) end; for i=#entities,1,-1 do if entities[i].id==e then table.remove(entities,i) end end; if selected==e then selected=nil; grabbed=false end end
local scrollMode=2
local scrollNames={'Slow','Normal','Fast'}
local held,heldSince,nextScroll=0,0,0
local function scrollInput()
    local up=IsDisabledControlPressed(0,172); local down=IsDisabledControlPressed(0,173)
    local dir=up==down and 0 or (up and -1 or 1)
    local now=GetGameTimer()
    if dir==0 then held=0; return 0 end
    if dir~=held or IsDisabledControlJustPressed(0,172) or IsDisabledControlJustPressed(0,173) then held=dir; heldSince=now; nextScroll=now+300; return dir end
    if now>=nextScroll then nextScroll=now+(now-heldSince>1000 and ({110,65,35})[scrollMode] or ({180,110,65})[scrollMode]); return dir end
    return 0
end
-- Apply incremental rotations about the attachment frame, not Euler sliders.
local function rotateOffset(t,axis,degrees)
    local x,y,z=math.rad(t[4]),math.rad(t[5]),math.rad(t[6])
    local cx,sx,cy,sy,cz,sz=math.cos(x),math.sin(x),math.cos(y),math.sin(y),math.cos(z),math.sin(z)
    local m={{cz*cy-sz*sx*sy,-sz*cx,cz*sy+sz*sx*cy},{sz*cy+cz*sx*sy,cz*cx,sz*sy-cz*sx*cy},{-cx*sy,sx,cx*cy}}
    local a,b=axis==1 and 2 or axis==2 and 3 or 1,axis==1 and 3 or axis==2 and 1 or 2
    local c,d=math.cos(math.rad(degrees)),math.sin(math.rad(degrees))
    for j=1,3 do local u,v=m[a][j],m[b][j]; m[a][j]=c*u-d*v; m[b][j]=d*u+c*v end
    x=math.asin(math.max(-1,math.min(1,m[3][2])))
    if math.abs(math.cos(x))>0.000001 then y=math.atan(-m[3][1],m[3][3]); z=math.atan(-m[1][2],m[2][2])
    else y=0; z=math.atan(m[2][1],m[1][1]) end
    t[4],t[5],t[6]=math.deg(x),math.deg(y),math.deg(z)
end
local adjustHeld,adjustStart,adjustNext,adjustRow=0,0,0,nil
local function adjustmentInput(row)
    local l,r=IsDisabledControlPressed(0,174),IsDisabledControlPressed(0,175)
    local dir=l==r and 0 or (l and -1 or 1)
    local now=GetGameTimer()
    if dir==0 or not row then adjustHeld=0; adjustRow=nil; return 0 end
    if dir~=adjustHeld or row~=adjustRow then adjustHeld=dir; adjustRow=row; adjustStart=now; adjustNext=now+280; return dir end
    if now>=adjustNext then adjustNext=now+(now-adjustStart>1200 and 35 or 85); return dir end
    return 0
end
local function editorEntry()
    if animationTarget=='Myself' then return nil end
    if selected and props[selected] then return selected,props[selected] end
    if animationTarget=='All Clones' then for _,item in ipairs(entities) do if props[item.id] then return item.id,props[item.id] end end end
end
local function updateSlot(e,entry,slot,new)
    if props[e]~=entry or not DoesEntityExist(slot.object) then notice('Prop no longer active'); return end
    if GetPedBoneIndex(e,new.bone)<0 then notice('Invalid bone'); return end
    if new.model~=slot.data.model then
        local h=joaat(new.model)
        if not IsModelInCdimage(h) or not IsModelValid(h) or IsModelAPed(h) or IsModelAVehicle(h) then notice('Invalid prop model'); return end
        RequestModel(h); local deadline=GetGameTimer()+3000
        while not HasModelLoaded(h) and GetGameTimer()<deadline do Wait(0) end
        if not HasModelLoaded(h) or props[e]~=entry then SetModelAsNoLongerNeeded(h); notice('Prop unavailable'); return end
        local v=GetEntityCoords(e); local o=CreateObjectNoOffset(h,v.x,v.y,v.z,false,false,false); SetModelAsNoLongerNeeded(h)
        if o==0 then notice('Prop creation failed'); return end
        SetEntityAsMissionEntity(o,true,true); SetEntityCollision(o,false,false)
        for i,old in ipairs(entry.objects) do if old==slot.object then entry.objects[i]=o; break end end
        DeleteEntity(slot.object); slot.object=o
    end
    slot.data=copyProp(new); attachLive(slot.object,e,slot.data)
end
local weaponList={'WEAPON_PISTOL','WEAPON_COMBATPISTOL','WEAPON_HEAVYPISTOL','WEAPON_SMG','WEAPON_CARBINERIFLE','WEAPON_ASSAULTRIFLE','WEAPON_PUMPSHOTGUN','WEAPON_SNIPERRIFLE','WEAPON_NIGHTSTICK','WEAPON_FLASHLIGHT'}
local library={}
do local raw=GetResourceKvpString('vs_clone_library'); if raw then local ok,v=pcall(json.decode,raw); if ok and type(v)=='table' then library=v end end end
local function persistLibrary() SetResourceKvp('vs_clone_library',json.encode(library)) end
local function captureClone(item,name)
    local e=item.id; local d={name=name,model=GetEntityModel(e),clothes={},accessories={},weapons=item.weapons or {},equipped=GetSelectedPedWeapon(e),behavior=item.behavior,frozen=item.frozen,invincible=item.invincible}
    for i=0,11 do d.clothes[i+1]={GetPedDrawableVariation(e,i),GetPedTextureVariation(e,i),GetPedPaletteVariation(e,i)} end
    for i=0,7 do d.accessories[i+1]={GetPedPropIndex(e,i),GetPedPropTextureIndex(e,i)} end
    return d
end
local function saveClone(item,name) library[#library+1]=captureClone(item,name); persistLibrary(); notice('Clone saved: '..name) end
local function loadClone(d,position,heading)
    local h=d.model; if not IsModelValid(h) or not IsModelAPed(h) then notice('Model unavailable'); return end
    RequestModel(h); local deadline=GetGameTimer()+5000; while not HasModelLoaded(h) and GetGameTimer()<deadline do Wait(0) end
    if not HasModelLoaded(h) then notice('Model load failed'); return end
    local v=position or placement(); local e=CreatePed(4,h,v.x,v.y,v.z,heading or GetEntityHeading(PlayerPedId()),false,false); SetModelAsNoLongerNeeded(h)
    if e==0 then notice('Clone creation failed'); return end
    for i,c in ipairs(d.clothes or {}) do SetPedComponentVariation(e,i-1,c[1],c[2],c[3]) end
    for i,c in ipairs(d.accessories or {}) do if c[1]>=0 then SetPedPropIndex(e,i-1,c[1],c[2],true) else ClearPedProp(e,i-1) end end
    register(e,d.name); local item=selectedItem(); item.weapons={}; for _,w in ipairs(d.weapons or {}) do GiveWeaponToPed(e,joaat(w),250,false,false); item.weapons[#item.weapons+1]=w end
    if d.equipped then SetCurrentPedWeapon(e,d.equipped,true) end
    item.frozen=d.frozen~=false; item.invincible=d.invincible~=false; item.behavior=groups[d.behavior] and d.behavior or 'Neutral'; applyFreeze(item); applyImmortal(item); applyBehavior(item); return e
end
local vehicleChoice=nil
local seatChoice=-1
local function nearestVehicle(e)
    local pos=GetEntityCoords(e); local best,dist=nil,60.0
    for _,v in ipairs(GetGamePool('CVehicle')) do local n=#(GetEntityCoords(v)-pos); if n<dist then best,dist=v,n end end
    return best
end
local function enterVehicle(warp)
    local e=pedTarget(); if not e then return end; local item=selectedItem(); local v=vehicleChoice
    if not v or not DoesEntityExist(v) then v=nearestVehicle(e) end
    if not v then notice('No nearby vehicle'); return end
    if seatChoice>=GetVehicleMaxNumberOfPassengers(v) or not IsVehicleSeatFree(v,seatChoice) then notice('Seat unavailable'); return end
    clearProps(e); ClearPedTasksImmediately(e); item.frozen=false; item.behavior='Neutral'; item.activity='Idle'; applyFreeze(item)
    if warp then SetPedIntoVehicle(e,v,seatChoice) else TaskEnterVehicle(e,v,15000,seatChoice,1.0,1,0) end
end

local scenes,cameras={},{}
local function readStore(key) local raw=GetResourceKvpString(key); if raw then local ok,v=pcall(json.decode,raw); if ok and type(v)=='table' then return v end end; return {} end
scenes=readStore('vs_scenes'); cameras=readStore('vs_cameras')
local function storeScenes() SetResourceKvp('vs_scenes',json.encode(scenes)) end
local function xyz(v) return {x=v.x,y=v.y,z=v.z} end
local function saveScene()
    local name=input('Scene name','Scene '..(#scenes+1)); if not name or name=='' then return end
    local d={name=name,entities={}}
    for _,item in ipairs(entities) do if DoesEntityExist(item.id) then
        local e=item.id; local t={name=item.name,model=GetEntityModel(e),kind=GetEntityType(e),pos=xyz(GetEntityCoords(e)),rot=xyz(GetEntityRotation(e,2)),frozen=item.frozen,invincible=item.invincible,visible=item.visible,collision=item.collision}
        if t.kind==1 then t.clone=captureClone(item,item.name) end
        d.entities[#d.entities+1]=t
    end end
    scenes[#scenes+1]=d; storeScenes(); notice('Scene saved: '..name)
end
local function loadScene(d)
    if input('Type LOAD to replace current scene','')~='LOAD' then return end
    for i=#entities,1,-1 do remove(entities[i].id) end
    local count=0
    for _,t in ipairs(d.entities or {}) do
        local e; local v=t.pos; local h=t.model
        if t.kind==1 then e=loadClone(t.clone,v,t.rot.z)
        elseif IsModelValid(h) then
            RequestModel(h); local deadline=GetGameTimer()+5000; while not HasModelLoaded(h) and GetGameTimer()<deadline do Wait(0) end
            if HasModelLoaded(h) then if t.kind==2 then e=CreateVehicle(h,v.x,v.y,v.z,t.rot.z,false,false) elseif t.kind==3 then e=CreateObjectNoOffset(h,v.x,v.y,v.z,false,false,false) end; SetModelAsNoLongerNeeded(h); if e and e~=0 then register(e,t.name) end end
        end
        if e and e~=0 and DoesEntityExist(e) then local item=selectedItem(); SetEntityRotation(e,t.rot.x,t.rot.y,t.rot.z,2,true); item.frozen=t.frozen; item.invincible=t.invincible; item.visible=t.visible; item.collision=t.collision; applyFreeze(item); applyImmortal(item); SetEntityVisible(e,item.visible,false); SetEntityCollision(e,item.collision,true); count=count+1 end
    end
    notice('Restored '..count..' / '..#d.entities..' entities')
end
local function saveCamera()
    local n=input('Camera name','Camera '..(#cameras+1)); if not n or n=='' then return end
    cameras[#cameras+1]={name=n,pos=xyz(cam and GetCamCoord(cam) or GetGameplayCamCoord()),rot=xyz(cam and GetCamRot(cam,2) or GetGameplayCamRot(2)),fov=cam and GetCamFov(cam) or GetGameplayCamFov()}; SetResourceKvp('vs_cameras',json.encode(cameras))
end
local function loadCamera(d)
    if not cam then cameraToggle() end; fov=d.fov; SetCamCoord(cam,d.pos.x,d.pos.y,d.pos.z); SetCamRot(cam,d.rot.x,d.rot.y,d.rot.z,2); SetCamFov(cam,fov); opened=false
end
local function rows() local r={}; local function add(n,f,adjust) r[#r+1]={n,f,adjust} end; local function link(n,p) add(n,function() go(p or n) end) end
if page=='Home' then link('Scene Management'); link('Camera Presets'); add(cam and 'Exit Free Camera' or 'Free Camera',cameraToggle); add('Clone My Character',clone); link('Entity Workshop'); link('Clone Management'); link('Clone Library'); link('Animation Center'); link('Animation Library'); link('Favorite Emotes'); link('Scenario Library'); link('Scene Manager'); link('Behavior Settings'); link('Studio Settings')
elseif page=='Scene Management' then add('Save current scene',saveScene); link('Scene Library'); link('Scene Manager'); add('Clear scene',function() if input('Type DELETE to clear scene','')=='DELETE' then for i=#entities,1,-1 do remove(entities[i].id) end end end)
elseif page=='Scene Library' then for i,d in ipairs(scenes) do link(d.name,'SceneSave:'..i) end; if #scenes==0 then add('No saved scenes',back) end
elseif page:sub(1,10)=='SceneSave:' then local i=tonumber(page:sub(11)); local d=scenes[i]; if d then add('Load scene',function() loadScene(d) end); add('Rename',function() local n=input('Scene name',d.name); if n and n~='' then d.name=n; storeScenes() end end); add('Duplicate',function() local copy=json.decode(json.encode(d)); copy.name=d.name..' copy'; scenes[#scenes+1]=copy; storeScenes() end); add('Delete',function() if input('Type DELETE','')=='DELETE' then table.remove(scenes,i); storeScenes(); back() end end) end
elseif page=='Camera Presets' then add('Save current camera',saveCamera); for i,d in ipairs(cameras) do link(d.name,'CameraSave:'..i) end
elseif page:sub(1,11)=='CameraSave:' then local i=tonumber(page:sub(12)); local d=cameras[i]; if d then add('Load camera',function() loadCamera(d) end); add('Delete camera',function() table.remove(cameras,i); SetResourceKvp('vs_cameras',json.encode(cameras)); back() end) end
elseif page=='Clone Management' then local item=selectedItem(); if item and IsEntityAPed(item.id) then add('Immortality: '..(item.invincible and 'On' or 'Off'),function() toggleImmortal(selectedItem()) end) end; link('Scene Manager'); link('Weapons & Equipment'); link('Vehicle Management'); link('Clone Library'); link('Behavior Settings'); link('Entity Properties'); link('Animation Center')
elseif page=='Weapons & Equipment' then
    local e=pedTarget; link('Give Weapon'); link('Equip Weapon'); add('Holster weapon',function() local p=e(); if p then SetCurrentPedWeapon(p,joaat('WEAPON_UNARMED'),true) end end)
    add('Remove all weapons',function() local p=e(); if p then RemoveAllPedWeapons(p,true); selectedItem().weapons={} end end)
    add('Toggle infinite ammo',function() local p=e(); if p then local item=selectedItem(); item.infiniteAmmo=not item.infiniteAmmo; SetPedInfiniteAmmoClip(p,item.infiniteAmmo); notice('Infinite ammo: '..tostring(item.infiniteAmmo)) end end)
    add('Aim at player',function() local p=e(); if p then local item=selectedItem(); item.frozen=false; applyFreeze(item); clearProps(p); ClearPedTasksImmediately(p); TaskAimGunAtEntity(p,PlayerPedId(),-1,false) end end)
elseif page=='Give Weapon' or page=='Equip Weapon' then
    local item=selectedItem(); local list=page=='Give Weapon' and weaponList or (item and item.weapons or {}); local giving=page=='Give Weapon'
    for _,w in ipairs(list) do add(w:gsub('WEAPON_',''):gsub('_',' '),function() local e=pedTarget(); if not e then return end; local item=selectedItem(); if giving then GiveWeaponToPed(e,joaat(w),250,false,true); item.weapons=item.weapons or {}; local found=false; for _,x in ipairs(item.weapons) do if x==w then found=true end end; if not found then item.weapons[#item.weapons+1]=w end end; SetCurrentPedWeapon(e,joaat(w),true) end) end
    if #list==0 then add('No weapons assigned',function() go('Give Weapon') end) end
elseif page=='Vehicle Management' then
    add('Use nearest vehicle',function() local e=pedTarget(); if e then vehicleChoice=nearestVehicle(e); notice(vehicleChoice and 'Vehicle selected' or 'No vehicle nearby') end end)
    link('Select Nearby Vehicle'); add('Seat: '..(seatChoice==-1 and 'Driver' or 'Passenger '..(seatChoice+1)),function() seatChoice=seatChoice>=6 and -1 or seatChoice+1 end)
    add('Enter vehicle',function() enterVehicle(false) end); add('Teleport into vehicle',function() enterVehicle(true) end)
    add('Exit vehicle',function() local e=pedTarget(); if e then local v=GetVehiclePedIsIn(e,false); if v~=0 then selectedItem().frozen=false; applyFreeze(selectedItem()); TaskLeaveVehicle(e,v,0) end end end)
    add('Cruise around',function() local e=pedTarget(); if e then local v=GetVehiclePedIsIn(e,false); if v~=0 and GetPedInVehicleSeat(v,-1)==e then TaskVehicleDriveWander(e,v,15.0,786603) else notice('Clone must be driving') end end end)
    add('Drive to waypoint',function() local e=pedTarget(); if not e then return end; local v=GetVehiclePedIsIn(e,false); local b=GetFirstBlipInfoId(8); if v==0 or GetPedInVehicleSeat(v,-1)~=e or not DoesBlipExist(b) then notice('Driver and waypoint required'); return end; local pos=GetBlipInfoIdCoord(b); TaskVehicleDriveToCoordLongrange(e,v,pos.x,pos.y,pos.z,15.0,786603,5.0) end)
    add('Stop driving',function() local e=pedTarget(); if e then local v=GetVehiclePedIsIn(e,false); if v~=0 and GetPedInVehicleSeat(v,-1)==e then ClearPedTasks(e); TaskVehicleTempAction(e,v,27,3000) end end end)
elseif page=='Select Nearby Vehicle' then
    local e=selected; if e and DoesEntityExist(e) then for _,v in ipairs(GetGamePool('CVehicle')) do local dist=#(GetEntityCoords(v)-GetEntityCoords(e)); if dist<60 then add(GetDisplayNameFromVehicleModel(GetEntityModel(v))..' '..math.floor(dist)..'m',function() vehicleChoice=v; back() end) end end end
    if #r==0 then add('No nearby vehicles',function() back() end) end
elseif page=='Clone Library' then
    add('Save selected clone',function() local e=pedTarget(); if e then local item=selectedItem(); local name=input('Clone name',item.name); if name and name~='' then saveClone(item,name) end end end)
    add('Save all clones',function() for _,item in ipairs(entities) do if DoesEntityExist(item.id) and IsEntityAPed(item.id) then saveClone(item,item.name) end end end)
    for i,d in ipairs(library) do link(d.name,'Saved Clone:'..i) end
elseif page:sub(1,12)=='Saved Clone:' then
    local i=tonumber(page:sub(13)); local d=library[i]; if d then add('Spawn saved clone',function() loadClone(d) end); add('Rename',function() local n=input('Clone name',d.name); if n and n~='' then d.name=n; persistLibrary() end end); add('Delete saved clone',function() if input('Type DELETE to confirm','')=='DELETE' then table.remove(library,i); persistLibrary(); back() end end) else add('Back',back) end
elseif page=='Entity Workshop' then for _,k in ipairs({'Ped','Vehicle','Object'}) do add('Create '..k,function() spawn(k) end) end; link('Precision Editor'); link('Entity Properties')
elseif page=='Animation Center' then
    add('Target: '..animationTarget,function() animationTarget=animationTarget=='Selected Clone' and 'Myself' or animationTarget=='Myself' and 'All Clones' or 'Selected Clone' end)
    add('Loop: '..tostring(loopAnim),function() loopAnim=not loopAnim end)
    add('Moving emotes: '..tostring(movingAnim),function() movingAnim=not movingAnim end)
    add('Cancel on movement: '..tostring(cancelMovement),function() cancelMovement=not cancelMovement end)
    add('Playback speed: '..playbackSpeed,function() playbackSpeed=playbackSpeed>=2.0 and 0.5 or playbackSpeed+0.25 end)
    link('Animation Library'); link('Favorite Emotes'); link('Scenario Library'); link('Live Prop Editor'); add('Stop animation',stopAnimation)
elseif page=='Live Prop Editor' then
    local e,entry=editorEntry()
    if not entry or #entry.slots==0 then add('Play a prop emote first',function() go('Animation Library') end)
    else
        propIndex=math.max(1,math.min(propIndex,#entry.slots)); local slot=entry.slots[propIndex]
        add('Target: '..(e==PlayerPedId() and 'Myself' or 'Clone'),function() end)
        add('Prop: '..slot.data.model,function() propIndex=propIndex%#entry.slots+1 end)
        add('Precision: '..(propStep==0.001 and 'Fine' or propStep==0.01 and 'Normal' or 'Coarse'),function() propStep=propStep==0.01 and 0.05 or propStep==0.05 and 0.001 or 0.01 end)
        for i,label in ipairs({'Move Left / Right (X)','Move Forward / Back (Y)','Move Up / Down (Z)','Tilt (X)','Lean (Y)','Turn (Z)'}) do
            local function adjust(sign)
                local new=copyProp(slot.data); if i<=3 then new.offset[i]=new.offset[i]+sign*propStep else rotateOffset(new.offset,i-3,sign*propStep*100) end
                slot.undo=copyProp(slot.data); updateSlot(e,entry,slot,new)
            end
            add(string.format('%s: %.3f',label,slot.data.offset[i]),function() local new=copyProp(slot.data); new.offset[i]=propDefaults[slot.key].offset[i]; slot.undo=copyProp(slot.data); updateSlot(e,entry,slot,new) end,adjust)
        end
        local bones={{'Left hand',18905},{'Right hand',57005},{'Left wrist',60309},{'Right finger',58866},{'Left finger',36029},{'Head',31086},{'Chest',24818}}
        local boneName=tostring(slot.data.bone)
        for _,b in ipairs(bones) do if b[2]==slot.data.bone then boneName=b[1] end end
        add('Attach to: '..boneName,function()
            local nextIndex=1; for i,b in ipairs(bones) do if b[2]==slot.data.bone then nextIndex=i%#bones+1; break end end
            local new=copyProp(slot.data); new.bone=bones[nextIndex][2]; slot.undo=copyProp(slot.data); updateSlot(e,entry,slot,new)
        end)
        add('Undo last adjustment',function() if slot.undo then local old=slot.undo; slot.undo=copyProp(slot.data); updateSlot(e,entry,slot,old) end end)
        add('Save for this target type',function() propOverrides[slot.key]=copyProp(slot.data); SetResourceKvp(slot.key,json.encode(slot.data)); notice('Attachment saved on this client') end)
        add('Reset to default',function() local original=propDefaults[slot.key]; if original then local new=copyProp(original); if new.model=='prop_pen_01' and slot.data.model~='prop_pen_01' then new.model=slot.data.model end; updateSlot(e,entry,slot,new); propOverrides[slot.key]=nil; DeleteResourceKvp(slot.key) end end)
        link('Advanced Prop Settings')
    end
elseif page=='Advanced Prop Settings' then
    local e,entry=editorEntry(); if entry and #entry.slots>0 then local slot=entry.slots[math.min(propIndex,#entry.slots)]; add('Advanced: change model',function() local m=input('Prop model',slot.data.model); if m and m~='' then local new=copyProp(slot.data); new.model=m; updateSlot(e,entry,slot,new) end end)
        add('Advanced: bone ID',function() local n=tonumber(input('Bone ID',tostring(slot.data.bone))); if n and n%1==0 then local new=copyProp(slot.data); new.bone=n; updateSlot(e,entry,slot,new) end end)
        add('Print offsets to F8',function() print('[Varnoxel Studio] '..slot.key..' '..json.encode(slot.data)) end)
    end
elseif page=='Animation Library' or page=='Favorite Emotes' then local list=page=='Favorite Emotes' and Studio.favorites or Studio.animations; add('Enter animation manually',function() local d=input('Animation dictionary',''); if not d or d=='' then return end; local c=input('Animation clip',''); if c and c~='' then animate({c,d,c}) end end); if page=='Favorite Emotes' then add('Add session favorite',function() local n=input('Favorite name',''); if not n or n=='' then return end; local d=input('Dictionary',''); if not d or d=='' then return end; local c=input('Clip',''); if c and c~='' then list[#list+1]={n,d,c} end end) end; add('Stop animation',stopAnimation); for _,a in ipairs(list) do if animationTarget~="Myself" or not a[1]:lower():find("clipboard",1,true) then add(a[1],function() animate(a) end) end end
elseif page=='Scenario Library' then for _,cat in ipairs(Studio.scenarios) do link(cat[1],'Scenario:'..cat[1]) end; add('Custom scenario',function() local s=input('Scenario name',''); if s and s~='' then scenario(s) end end); add('Stop scenario',stopAnimation)
elseif page:sub(1,9)=='Scenario:' then for _,cat in ipairs(Studio.scenarios) do if page=='Scenario:'..cat[1] then for _,s in ipairs(cat[2]) do if animationTarget~="Myself" or not s[2]:lower():find("clipboard",1,true) then add(s[1],function() scenario(s[2]) end) end end end end
elseif page=='Scene Manager' then link('Entity Properties'); link('Precision Editor'); for _,item in ipairs(entities) do if DoesEntityExist(item.id) then add((selected==item.id and '[Selected] ' or '')..item.name,function() grabbed=false; selected=item.id; notice('Selected '..item.name) end) end end; add('Delete all entities',function() for i=#entities,1,-1 do remove(entities[i].id) end end)
elseif page=='Behavior Settings' then local item=selectedItem(); if item and IsEntityAPed(item.id) then add('Current: '..item.behavior..' / '..item.activity,function() end); for _,mode in ipairs({'Enemy','Neutral','Friendly'}) do add(mode,function() item.behavior=mode; item.activity='Idle'; applyBehavior(item); notice(mode..(item.frozen and ' (unfreeze to activate)' or '')) end) end; for _,mode in ipairs({'Follow','Flee','Wander','Idle'}) do add(mode,function() if item.behavior=='Enemy' then notice('Choose Neutral or Friendly first'); return end; item.activity=mode; applyBehavior(item) end) end; add('Fight Back',function() item.behavior='Neutral'; item.activity='Defend'; applyBehavior(item) end); add('Reset Behavior',function() item.behavior='Neutral'; item.activity='Idle'; applyBehavior(item) end) else add('Select a character first',function() go('Scene Manager') end) end
elseif page=='Entity Properties' then link('Behavior Settings'); add('Rename selected',function() local e=target(); if e then local n=input('Entity name',''); if n and n~='' then for _,item in ipairs(entities) do if item.id==e then item.name=n end end end end end); for _,prop in ipairs({'frozen','invincible','visible','collision'}) do add(prop=='invincible' and ('Immortality: '..(selectedItem() and selectedItem().invincible and 'On' or 'Off')) or 'Toggle '..prop,function() local e=target(); if not e then return end; for _,item in ipairs(entities) do if item.id==e then if prop=='invincible' then toggleImmortal(item); return end; item[prop]=not item[prop]; if prop=='frozen' then applyFreeze(item); if IsEntityAPed(e) and (item.behavior~='Neutral' or item.activity~='Idle') then applyBehavior(item) end elseif prop=='invincible' then applyImmortal(item) elseif prop=='visible' then SetEntityVisible(e,item[prop],false) else SetEntityCollision(e,item[prop],true) end; notice(prop..': '..tostring(item[prop])) end end end) end; add('Delete selected',function() local e=target(); if e then remove(e) end end)
elseif page=='Precision Editor' then for _,axis in ipairs({'X','Y','Z','Heading'}) do for _,delta in ipairs({-1,1}) do add(axis..(delta>0 and ' +' or ' -'),function() local e=target(); if not e then return end; local v=GetEntityCoords(e); if axis=='Heading' then SetEntityHeading(e,GetEntityHeading(e)+delta*5) else SetEntityCoordsNoOffset(e,v.x+(axis=='X' and delta*.1 or 0),v.y+(axis=='Y' and delta*.1 or 0),v.z+(axis=='Z' and delta*.1 or 0),false,false,false) end end) end end
elseif page=='Studio Settings' then add('Scroll speed: '..scrollNames[scrollMode],function() scrollMode=scrollMode%3+1 end); add('Camera speed: '..speed,function() speed=speed%12+2 end); add('Camera FOV: '..fov,function() fov=fov>=90 and 30 or fov+10; if cam then SetCamFov(cam,fov) end end) end; return r end
local function text(x,y,s,scale) SetTextFont(0); SetTextScale(0,scale); SetTextColour(245,240,244,255); SetTextOutline(); BeginTextCommandDisplayText('STRING'); AddTextComponentSubstringPlayerName(s); EndTextCommandDisplayText(x,y) end
RegisterCommand('studio',function() if not cam and not busy then opened=not opened end end,false)
RegisterKeyMapping('studio','Open / Close Varnoxel Scene Studio','keyboard','F7')
-- Ambient entities are deliberately not added to the owned scene list.
local function spoonAllowed(e)
    if not e or e==0 or not DoesEntityExist(e) or e==PlayerPedId() then return false end
    local kind=GetEntityType(e)
    if kind==1 then return not IsPedAPlayer(e) and not IsPedInAnyVehicle(e,false) end
    if kind==2 then
        for seat=-1,GetVehicleMaxNumberOfPassengers(e)-1 do
            local occupant=GetPedInVehicleSeat(e,seat)
            if occupant~=0 and IsPedAPlayer(occupant) then return false end
        end
        return true
    end
    return kind==3 and not IsEntityAttached(e)
end
local function spoonControl(e)
    if not NetworkGetEntityIsNetworked(e) or NetworkHasControlOfEntity(e) then return true end
    NetworkRequestControlOfEntity(e)
    return NetworkHasControlOfEntity(e)
end
local function spoonSelect(v,f)
    grabbed=false; spoonTarget=nil; spoonOffset=nil
    local endpoint=v+f*100.0
    local ray=StartExpensiveSynchronousShapeTestLosProbe(v.x,v.y,v.z,endpoint.x,endpoint.y,endpoint.z,31,PlayerPedId(),7)
    local status,hit,point,normal,e=GetShapeTestResult(ray)
    if status~=2 or not hit or hit==0 or not spoonAllowed(e) then notice('No movable entity at crosshair'); return end
    spoonTarget=e
    for _,item in ipairs(entities) do if item.id==e then selected=e; break end end
    local kind=GetEntityType(e)
    notice((kind==1 and 'Character' or kind==2 and 'Vehicle' or 'Object')..' selected')
end
local function spoonGrab(v,f)
    if grabbed then grabbed=false; spoonOffset=nil; return end
    local e=spoonTarget or selected
    if not spoonAllowed(e) then notice('Select a movable entity first'); return end
    if not spoonControl(e) then notice('Entity control unavailable; try again'); return end
    spoonTarget=e
    local offset=GetEntityCoords(e)-v
    distance=math.max(1.0,math.min(100.0,offset.x*f.x+offset.y*f.y+offset.z*f.z))
    spoonOffset=offset-f*distance
    grabbed=true
end
CreateThread(function() while true do if not opened and not cam then Wait(150) else Wait(0); if not busy then if cam then DisableAllControlActions(0) elseif opened then for _,control in ipairs({172,173,191,177,200}) do DisableControlAction(0,control,true) end end; if opened then local r=rows(); cursor=math.max(1,math.min(cursor,#r)); local first=math.max(1,cursor-8); DrawRect(.165,.095,.29,.105,12,13,16,250); DrawRect(.285,.095,.05,.105,48,15,25,250); DrawRect(.165,.148,.29,.004,181,27,57,255); text(.035,.052,'~r~V~s~  VARNOXEL STUDIOS',.28); text(.035,.078,'SCENE STUDIO',.55); text(.035,.117,'INNOVATION WITHOUT LIMITATIONS',.22); text(.252,.128,'v0.4.4 ALPHA',.19); DrawRect(.165,.162,.29,.024,30,32,37,255); text(.03,.151,page=='Home' and 'MAIN MENU' or page,.24); text(.268,.151,cursor..' / '..#r,.22); for i=first,math.min(#r,first+8) do local y=.192+(i-first)*.035; if i==cursor then DrawRect(.165,y,.29,.034,143,20,49,245) else DrawRect(.165,y,.29,.034,20,20,26,230) end; text(.03,y-.013,r[i][1],.31) end; text(.03,.52,'Enter: Select | Backspace: Back | Esc: Close',.25); if page=='Live Prop Editor' then DisableControlAction(0,174,true); DisableControlAction(0,175,true); text(.03,.55,'Hold Left / Right: Adjust | Enter: Reset axis',.25) end; local delta=scrollInput(); local adj=adjustmentInput(page=='Live Prop Editor' and r[cursor] and r[cursor][3] and cursor or nil); if delta~=0 and #r>0 then cursor=(cursor-1+delta)%#r+1 elseif page=='Live Prop Editor' and r[cursor] and r[cursor][3] and adj~=0 then r[cursor][3](adj) elseif IsDisabledControlJustPressed(0,191) and r[cursor] then local action=r[cursor][2]; busy=true; CreateThread(function() local ok,err=pcall(action); if not ok then notice(tostring(err)) end; busy=false end) elseif IsDisabledControlJustPressed(0,177) then back() elseif IsDisabledControlJustPressed(0,200) then opened=false end
elseif cam then local r=GetCamRot(cam,2); r=vector3(math.max(-89,math.min(89,r.x-GetDisabledControlNormal(0,2)*8)),0,r.z-GetDisabledControlNormal(0,1)*8); SetCamRot(cam,r.x,0,r.z,2); local v=GetCamCoord(cam); local f=forward(r); local right=vector3(math.cos(math.rad(r.z)),math.sin(math.rad(r.z)),0); local step=speed*GetFrameTime()*(IsDisabledControlPressed(0,21) and 4 or 1); if IsDisabledControlPressed(0,32) then v=v+f*step end; if IsDisabledControlPressed(0,33) then v=v-f*step end; if IsDisabledControlPressed(0,35) then v=v+right*step end; if IsDisabledControlPressed(0,34) then v=v-right*step end; if IsDisabledControlPressed(0,22) then v=v+vector3(0,0,step) end; if IsDisabledControlPressed(0,36) then v=v-vector3(0,0,step) end; SetCamCoord(cam,v.x,v.y,v.z); SetFocusPosAndVel(v.x,v.y,v.z,0,0,0); DrawRect(.5,.5,.012,.002,255,255,255,230); DrawRect(.5,.5,.001,.02,255,255,255,230); text(.30,.92,'E Select Entity | G Grab / Release | Scroll Distance | Backspace Exit',.32); if IsDisabledControlJustPressed(0,38) then spoonSelect(v,f) end; if IsDisabledControlJustPressed(0,47) then spoonGrab(v,f) end; if IsDisabledControlJustPressed(0,241) then distance=math.min(100,distance+.5) elseif IsDisabledControlJustPressed(0,242) then distance=math.max(1,distance-.5) end; if grabbed then if not spoonAllowed(spoonTarget) or not spoonControl(spoonTarget) then grabbed=false; spoonOffset=nil; notice('Entity unavailable; released') else local p=v+f*distance+spoonOffset; SetEntityCoordsNoOffset(spoonTarget,p.x,p.y,p.z,false,false,false) end end; if IsDisabledControlJustPressed(0,177) then cameraOff(); opened=false end end end end end end)
AddEventHandler('onResourceStop',function(n) if n~=GetCurrentResourceName() then return end; for e in pairs(props) do clearProps(e) end; if personalAnim then ClearPedTasksImmediately(PlayerPedId()) end; cameraOff(); for i=#entities,1,-1 do remove(entities[i].id) end; for _,hash in pairs(groups) do RemoveRelationshipGroup(hash) end end)
