'use strict';

// A prior burial excludes a recruit even when the fresh character template has HP.
// The officially re-hired predecessor is the sole exception to that history.
const formerPlayer=(s,id)=>s.predecessor?.hire&&s.predecessor.memberId===id;
const availableMember=(s,id)=>!!s.characters[id]&&!s.characters[id].buried&&
  (!s.buriedRecruitIds?.includes(id)||formerPlayer(s,id))&&
  (s.predecessor?.memberId!==id||s.predecessor.hire||!s.playerProfile?.created||s.playerProfile.memberId===id);
module.exports={formerPlayer,availableMember};
