const features=[
 'CAPTURE','1X1','1X1_VIPER','1X1_VIPER_TURN','1X1_BOMB_205',
 '104','105','106','106_TURN','107','110','ATTACK_LOCK','FALLEN_ALLIES','BORROWED_105','3X3_BOMB_205'
];

export async function activateDuardinClient(client,timeoutMs=3000){
 let timeout;
 let capabilities;
 try{
  const response=await Promise.race([
   new Promise(resolve=>{timeout=setTimeout(resolve,timeoutMs);}),
   client.rpc('chaotic_get_duardin_client_capabilities')
  ]);
  if(response?.error==null)capabilities=response?.data;
 }catch{
  // A legacy or unreachable backend must never enable the extended RPCs.
 }finally{
  clearTimeout(timeout);
 }
 const enabled=capabilities?.protocol===1;
 for(const feature of features)globalThis['CHAOTIC_DUARDIN_'+feature+'_STAGING']=enabled;
 globalThis.CHAOTIC_DUARDIN_1X1_EXPLICIT_DEFENSE_STAGING=enabled&&capabilities.explicit_defense_1x1===true;
 return enabled;
}
